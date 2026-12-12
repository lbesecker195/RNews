defmodule RNews.IndexNow do
  @moduledoc """
  Tells search engines about new and changed articles through
  [IndexNow](https://www.indexnow.org). One request reaches all that take part:
  Bing, Yandex, Naver, Seznam and Yep. Google does not; it reads the sitemap.

  Each site has its own key, which the search engines look up at
  `/<key>.txt` on the site to check that the site sent its pages itself.
  """

  import Ecto.Query, warn: false

  alias RNews.{News, Repo, Sites}
  alias RNews.News.Tags
  alias RNews.Sites.Site
  alias RNewsWeb.Site.Paths

  @endpoint "https://api.indexnow.org/indexnow"
  @max_urls 10_000

  @doc "The site's key. It is public, and always the same."
  def key(%Site{id: id}) do
    secret = Application.fetch_env!(:rnews, RNewsWeb.Endpoint)[:secret_key_base]
    hash = :crypto.mac(:hmac, :sha256, secret, "indexnow:#{id}")
    "indexnow-" <> (hash |> binary_part(0, 16) |> Base.encode16(case: :lower))
  end

  @doc """
  Sends the articles and tag pages of `site`, in every language, that are new
  or changed since the last time: all of them the first time. Returns how many pages it
  sent. After an error the next call sends the same ones again.
  """
  def submit(%Site{} = site) do
    # Leaves out the last minute, as more may still be saved with that time.
    until = DateTime.add(DateTime.utc_now(:second), -1, :minute)
    urls = urls(site, until)

    with :ok <- send_urls(site, urls) do
      # Not through a changeset, which would also change the site's updated_at.
      Repo.update_all(from(s in Site, where: s.id == ^site.id), set: [indexnow_at: until])
      {:ok, length(urls)}
    end
  end

  def enabled?, do: Keyword.get(config(), :enabled, false)

  defp urls(site, until) do
    base = Sites.public_url(site)

    for locale <- Sites.locales(site),
        {path, pages} <- [
          {&Paths.article_path/2, News.list_for_sitemap(site, locale, site.indexnow_at)},
          {&Paths.tag_path(&1, &2.slug), Tags.list_for_sitemap(site, locale, site.indexnow_at)}
        ],
        page <- pages,
        DateTime.before?(page.updated_at, until),
        do: base <> path.(locale, page)
  end

  defp send_urls(site, urls) do
    urls
    |> Enum.chunk_every(@max_urls)
    |> Enum.reduce_while(:ok, fn chunk, :ok ->
      case post(site, chunk) do
        # 202: accepted, and the key will be checked.
        {:ok, %{status: status}} when status in [200, 202] -> {:cont, :ok}
        {:ok, %{status: status, body: body}} -> {:halt, {:error, {status, body}}}
        {:error, exception} -> {:halt, {:error, exception}}
      end
    end)
  end

  defp post(site, urls) do
    base = Sites.public_url(site)
    key = key(site)

    body = %{
      host: URI.parse(base).host,
      key: key,
      keyLocation: "#{base}/#{key}.txt",
      urlList: urls
    }

    [url: @endpoint, json: body]
    |> Keyword.merge(Keyword.get(config(), :req_options, []))
    |> Req.post()
  end

  defp config, do: Application.get_env(:rnews, __MODULE__, [])
end
