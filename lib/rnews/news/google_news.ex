defmodule RNews.News.GoogleNews do
  @moduledoc """
  Searches the public Google News RSS feed.

  A category's keywords become one OR query restricted to the category's
  lookback window (`when:12h`, `when:2d`, ...) or to one past day. Each feed
  item carries the headline, publisher, publisher site and publication time;
  the window is re-applied on `published_at` because Google's is approximate.

  Tests swap the HTTP layer with `config :rnews, :google_news_req_options,
  plug: {Req.Test, RNews.News.GoogleNews}`.
  """

  alias RNews.Sites.Category

  defmodule Item do
    @moduledoc "One story from the Google News feed."
    defstruct [:id, :title, :publisher, :publisher_url, :link, :published_at, rank: 0]

    @type t :: %__MODULE__{
            id: String.t(),
            title: String.t(),
            publisher: String.t() | nil,
            publisher_url: String.t() | nil,
            link: String.t(),
            published_at: DateTime.t() | nil,
            rank: non_neg_integer()
          }

    @doc "The publisher's bare domain, e.g. `apnews.com`."
    def domain(%__MODULE__{publisher_url: url}) when is_binary(url) do
      case URI.parse(url) do
        %URI{host: host} when is_binary(host) -> String.replace_prefix(host, "www.", "")
        _ -> nil
      end
    end

    def domain(_), do: nil
  end

  @doc "Fetches the feed for a category and returns items inside its window."
  def fetch(%Category{} = category, now \\ DateTime.utc_now(:second)) do
    cutoff = DateTime.add(now, -category.lookback_hours, :hour)

    with {:ok, items} <- search(search_url(category.keywords, category.lookback_hours)) do
      {:ok,
       Enum.filter(items, fn item ->
         is_nil(item.published_at) or DateTime.compare(item.published_at, cutoff) != :lt
       end)}
    end
  end

  @doc "Fetches the feed for a category and returns the items published on `day` (UTC)."
  def fetch_day(%Category{} = category, %Date{} = day) do
    with {:ok, items} <- category.keywords |> day_searches() |> search_all(day) do
      {:ok, Enum.filter(items, &(&1.published_at && DateTime.to_date(&1.published_at) == day))}
    end
  end

  # Google ignores the dates of a search with many words, and then returns
  # stories of any day. 24 words were still few enough in December 2026, with
  # the ORs between the keywords and the dates counted.
  @day_search_words 22

  defp day_searches(keywords) do
    words = keywords |> Enum.map(&(length(String.split(&1)) + 1)) |> Enum.sum()

    if words > @day_search_words,
      do: Enum.chunk_every(keywords, ceil(length(keywords) / 2)),
      else: [keywords]
  end

  # One feed's stories, or those of several in the order of their ranks.
  defp search_all(searches, day) do
    Enum.reduce_while(searches, {:ok, []}, fn keywords, {:ok, found} ->
      case search(search_url(keywords, day)) do
        {:ok, items} -> {:cont, {:ok, found ++ items}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, items} -> {:ok, items |> Enum.sort_by(& &1.rank) |> Enum.uniq_by(& &1.id)}
      error -> error
    end
  end

  defp search(url) do
    request =
      [
        url: url,
        headers: [
          {"user-agent", "Mozilla/5.0 (compatible; RNewsBot/1.0)"},
          {"accept", "application/rss+xml, application/xml;q=0.9, */*;q=0.8"}
        ],
        decode_body: false,
        receive_timeout: 20_000,
        retry: :safe_transient,
        max_retries: 2
      ]
      |> Keyword.merge(Application.get_env(:rnews, :google_news_req_options, []))

    case Req.get(request) do
      {:ok, %Req.Response{status: 200, body: body}} ->
        parse(body)

      {:ok, %Req.Response{status: status}} ->
        {:error, "Google News answered HTTP #{status}"}

      {:error, exception} ->
        {:error, "Google News request failed: #{Exception.message(exception)}"}
    end
  end

  @doc """
  Builds the RSS search URL, for the last `lookback_hours` or for one day.

      iex> RNews.News.GoogleNews.search_url(["electric vehicles", "EV"], 24)
      "https://news.google.com/rss/search?q=%28%22electric+vehicles%22+OR+EV%29+when%3A1d&hl=en-US&gl=US&ceid=US%3Aen"

  """
  def search_url(keywords, window) do
    terms =
      Enum.map(keywords, fn keyword ->
        keyword = String.replace(keyword, "\"", "")
        if String.contains?(keyword, " "), do: ~s("#{keyword}"), else: keyword
      end)

    query =
      case terms do
        [single] -> single
        many -> "(" <> Enum.join(many, " OR ") <> ")"
      end

    edition =
      Application.get_env(:rnews, :google_news_edition, hl: "en-US", gl: "US", ceid: "US:en")

    params = [q: "#{query} #{window(window)}"] ++ edition

    "https://news.google.com/rss/search?" <> URI.encode_query(params)
  end

  defp window(%Date{} = day), do: "after:#{day} before:#{Date.add(day, 1)}"
  defp window(hours) when rem(hours, 24) == 0, do: "when:#{div(hours, 24)}d"
  defp window(hours), do: "when:#{hours}h"

  @doc "Parses an RSS document into items, in feed (relevance) order."
  def parse(xml) when is_binary(xml) do
    case Saxy.SimpleForm.parse_string(xml) do
      {:ok, {"rss", _attrs, children}} ->
        items =
          children
          |> child_elements("channel")
          |> Enum.flat_map(fn {_, _, channel} -> child_elements(channel, "item") end)
          |> Enum.with_index()
          |> Enum.map(fn {{_, _, item}, index} -> to_item(item, index) end)
          |> Enum.reject(&(&1.title in [nil, ""] or &1.link in [nil, ""]))

        {:ok, items}

      {:ok, _other} ->
        {:error, "Google News returned something other than RSS"}

      {:error, error} ->
        {:error, "Could not parse the Google News feed: #{Exception.message(error)}"}
    end
  end

  defp to_item(children, index) do
    publisher = text(children, "source")
    raw_title = text(children, "title") || ""

    %Item{
      id: text(children, "guid") || text(children, "link"),
      title: strip_publisher(raw_title, publisher),
      publisher: publisher,
      publisher_url: attr(children, "source", "url"),
      link: text(children, "link"),
      published_at: parse_date(text(children, "pubDate")),
      rank: index
    }
  end

  # Google appends " - Publisher" to every headline.
  defp strip_publisher(title, publisher) when is_binary(publisher) do
    title |> String.replace_suffix(" - " <> publisher, "") |> String.trim()
  end

  defp strip_publisher(title, _), do: String.trim(title)

  defp child_elements(children, name) do
    for {^name, _attrs, _content} = element <- children, do: element
  end

  defp text(children, name) do
    case child_elements(children, name) do
      [{_, _, content} | _] ->
        content
        |> Enum.map(fn
          text when is_binary(text) -> text
          {:cdata, text} -> text
          _ -> ""
        end)
        |> Enum.join()
        |> String.trim()
        |> case do
          "" -> nil
          text -> text
        end

      [] ->
        nil
    end
  end

  defp attr(children, name, attr_name) do
    case child_elements(children, name) do
      [{_, attrs, _} | _] -> Enum.find_value(attrs, fn {k, v} -> if k == attr_name, do: v end)
      [] -> nil
    end
  end

  @months ~w(Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec)

  @doc false
  # RFC 1123, as Google sends it: "Wed, 09 Dec 2026 10:14:48 GMT".
  def parse_date(nil), do: nil

  def parse_date(value) do
    with [_, day, month, year, h, m, s] <-
           Regex.run(~r/(\d{1,2}) (\w{3}) (\d{4}) (\d{2}):(\d{2}):(\d{2})/, value),
         index when is_integer(index) <- Enum.find_index(@months, &(&1 == month)),
         {:ok, date} <- Date.new(String.to_integer(year), index + 1, String.to_integer(day)),
         {:ok, time} <- Time.new(String.to_integer(h), String.to_integer(m), String.to_integer(s)),
         {:ok, datetime} <- DateTime.new(date, time, "Etc/UTC") do
      datetime
    else
      _ -> nil
    end
  end
end
