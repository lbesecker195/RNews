defmodule RNews.News.Engagement do
  @moduledoc """
  Turns a Google News search into stories and picks which to write about:
  the least engaging of the top 10 on-topic stories.

  Headlines from different outlets about the same event are clustered into
  one story. Google News RSS carries no click or share counts, so engagement
  is estimated from what the feed does show:

    * **Coverage** (dominant) - how many different outlets run the story.
    * **Prominence** - Google's own ranking of the story's best headline.
    * **Recency** - newer stories inside the lookback window score higher.

  A story is **on-topic** when one of its headlines contains every word of
  one of the category's keywords (plurals match: "CEOs" counts for "CEO").
  Google also matches article bodies, so a headline without any keyword is
  usually a passing mention. The fact-extraction step confirms the topic
  again from the article itself.
  """

  alias RNews.News.GoogleNews.Item

  defmodule Story do
    @moduledoc "Headlines from one or more outlets about the same event."
    defstruct items: [], score: 0.0, coverage: 1

    @doc "The best-ranked item, used as the story's headline."
    def lead(%__MODULE__{items: [lead | _]}), do: lead
  end

  @top 10

  @stopwords ~w(the a an and or but of to in on for with at by from as is are was were be been
    has have had it its this that these those after before over under into about amid says
    say said new will would could can may might than then not no yes how why what who when
    where which while more most less up down out off just also report reports)

  @similarity 0.5
  @min_shared 2

  @doc "Clusters `items` into scored stories, in Google's order."
  def stories(items, lookback_hours, now \\ DateTime.utc_now(:second)) do
    total = max(length(items), 1)

    items
    |> Enum.sort_by(& &1.rank)
    |> cluster()
    |> Enum.map(&score(&1, lookback_hours, total, now))
  end

  @doc """
  The order to try stories in: the top `top` on-topic stories by Google's
  ranking, least engaging first.
  """
  def least_engaging(stories, keywords, top \\ @top) do
    stories
    |> Enum.filter(&on_topic?(&1, keywords))
    |> Enum.sort_by(&Story.lead(&1).rank)
    |> Enum.take(top)
    |> Enum.sort_by(&{&1.score, -Story.lead(&1).rank})
  end

  @doc "True when one of the story's headlines contains one of `keywords`."
  def on_topic?(%Story{items: items}, keywords) do
    headline_words = items |> Enum.flat_map(&words(&1.title)) |> MapSet.new()

    Enum.any?(keywords, fn keyword ->
      case words(keyword) do
        [] -> false
        keyword_words -> Enum.all?(keyword_words, &MapSet.member?(headline_words, &1))
      end
    end)
  end

  @doc """
  True when two headlines are about the same event. Used both for
  clustering and to skip stories a category has already covered.
  """
  def same_story?(title_a, title_b) when is_binary(title_a) and is_binary(title_b) do
    similar?(MapSet.new(tokens(title_a)), MapSet.new(tokens(title_b)))
  end

  def same_story?(_, _), do: false

  defp cluster(items) do
    items
    |> Enum.reduce([], fn item, clusters ->
      item_tokens = item.title |> tokens() |> MapSet.new()

      case Enum.find_index(clusters, fn {cluster_tokens, _} ->
             similar?(cluster_tokens, item_tokens)
           end) do
        nil ->
          clusters ++ [{item_tokens, [item]}]

        index ->
          # Compare against the lead headline only, so clusters cannot drift.
          List.update_at(clusters, index, fn {cluster_tokens, members} ->
            {cluster_tokens, members ++ [item]}
          end)
      end
    end)
    |> Enum.map(fn {_tokens, members} -> %Story{items: members} end)
  end

  defp score(%Story{items: items} = story, lookback_hours, total, now) do
    lead = hd(items)
    coverage = items |> Enum.map(&(Item.domain(&1) || &1.publisher)) |> Enum.uniq() |> length()

    prominence = 1.0 - lead.rank / total

    newest =
      items
      |> Enum.map(& &1.published_at)
      |> Enum.reject(&is_nil/1)
      |> Enum.max(DateTime, fn -> nil end)

    recency =
      case newest do
        nil ->
          0.5

        published_at ->
          age_hours = max(DateTime.diff(now, published_at, :second), 0) / 3600
          max(0.0, 1.0 - age_hours / max(lookback_hours, 1))
      end

    score = 3.0 * :math.log(1 + coverage) + 1.5 * prominence + 1.0 * recency

    %{story | coverage: coverage, score: Float.round(score, 4)}
  end

  defp similar?(a, b) do
    shared = MapSet.size(MapSet.intersection(a, b))
    smaller = min(MapSet.size(a), MapSet.size(b))
    smaller > 0 and shared >= min(@min_shared, smaller) and shared / smaller >= @similarity
  end

  @doc "The words of `text` that say what it is about: lowercase, without common words."
  def tokens(text) do
    text
    |> String.downcase()
    |> String.replace(~r/[^\p{L}\p{N}\s]/u, " ")
    |> String.split()
    |> Enum.reject(&(&1 in @stopwords or String.length(&1) < 3))
  end

  # Lowercased words with a plural "s" dropped, so "EVs" matches "EV".
  defp words(text) do
    text
    |> String.downcase()
    |> String.replace(~r/[^\p{L}\p{N}\s]/u, " ")
    |> String.split()
    |> Enum.map(&singular/1)
  end

  defp singular(word) do
    if String.length(word) >= 3 and String.ends_with?(word, "s") and
         not String.ends_with?(word, "ss") do
      String.slice(word, 0..-2//1)
    else
      word
    end
  end
end
