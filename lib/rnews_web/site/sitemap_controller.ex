defmodule RNewsWeb.Site.SitemapController do
  @moduledoc """
  What a news site has for search engines: robots.txt, its sitemaps, and the
  key that lets `RNews.IndexNow` send its new pages.

  `sitemap.xml` is an index of one sitemap per language, because a sitemap may
  hold at most 50,000 pages, and of the news sitemap, which has the articles of
  the last two days in every language, with what Google News asks for. A news
  sitemap may hold 1,000, so on a busy site the first languages go first.

  The `hreflang` alternates are in each page's head instead of here: listing
  every language under every URL grows with the square of the languages, and
  would pass the 50 MB a sitemap may be.
  """
  use RNewsWeb, :controller

  alias RNews.{IndexNow, News, Sites}
  alias RNews.News.Tags
  alias RNewsWeb.Site.{Paths, XML}

  @sitemaps "http://www.sitemaps.org/schemas/sitemap"
  @news_days 2
  @news_articles 1_000

  @doc "Allows everything and names the sitemaps, so search engines find them."
  def robots(conn, _params) do
    base = Sites.public_url(conn.assigns.current_site)

    text(conn, """
    User-agent: *
    Allow: /

    Sitemap: #{base}/sitemap.xml
    Sitemap: #{base}#{Paths.sitemap_path("news")}
    """)
  end

  @doc "The file that holds the site's IndexNow key, which is also its name."
  def indexnow_key(conn, _params) do
    key = IndexNow.key(conn.assigns.current_site)

    if conn.request_path == "/#{key}.txt",
      do: text(conn, key),
      else: send_resp(conn, 404, "")
  end

  def index(conn, _params) do
    site = conn.assigns.current_site

    sitemaps =
      for name <- ["news" | Sites.locales(site)] do
        "<sitemap><loc>#{XML.escape(Sites.public_url(site) <> Paths.sitemap_path(name))}</loc></sitemap>"
      end

    send_xml(conn, "sitemapindex", sitemaps)
  end

  def show(conn, %{"file" => "news.xml"}) do
    site = conn.assigns.current_site
    since = DateTime.add(DateTime.utc_now(:second), -@news_days, :day)

    entries =
      Sites.locales(site)
      |> Enum.flat_map(fn locale ->
        for article <- News.list_published_since(site, locale, since), do: {locale, article}
      end)
      |> Enum.take(@news_articles)
      |> Enum.map(&news_entry(site, &1))

    send_xml(
      conn,
      "urlset",
      entries,
      ~s( xmlns:news="http://www.google.com/schemas/sitemap-news/0.9")
    )
  end

  def show(conn, %{"file" => file}) do
    site = conn.assigns.current_site
    locale = String.replace_suffix(file, ".xml", "")

    if locale in Sites.locales(site),
      do: send_xml(conn, "urlset", urls(site, locale)),
      else: send_resp(conn, 404, "")
  end

  defp news_entry(site, {locale, article}) do
    "<url><loc>#{XML.escape(Sites.public_url(site) <> Paths.article_path(locale, article))}</loc>" <>
      "<news:news><news:publication><news:name>#{XML.escape(site.name)}</news:name>" <>
      "<news:language>#{news_language(locale)}</news:language></news:publication>" <>
      "<news:publication_date>#{DateTime.to_iso8601(article.published_at)}</news:publication_date>" <>
      "<news:title>#{XML.escape(article.title)}</news:title></news:news></url>"
  end

  # Google News has its own code for Chinese.
  defp news_language("zh"), do: "zh-cn"
  defp news_language(locale), do: locale

  defp urls(site, locale) do
    categories = Sites.list_public_categories(site)
    articles = News.list_for_sitemap(site, locale)
    newest = newest_by_category(articles)

    pages =
      [{Paths.home_path(locale), newest |> Map.values() |> latest()}] ++
        Enum.map(categories, &{Paths.category_path(locale, &1.slug), newest[&1.slug]}) ++
        Enum.map(
          News.list_months(site, locale),
          &{Paths.archive_path(locale, &1.category, &1.month), &1.updated_at}
        ) ++
        Enum.map(
          Tags.list_for_sitemap(site, locale),
          &{Paths.tag_path(locale, &1.slug), &1.updated_at}
        ) ++
        Enum.map(articles, &{Paths.article_path(locale, &1), &1.updated_at})

    for {path, updated_at} <- pages do
      lastmod =
        if updated_at, do: "<lastmod>#{DateTime.to_iso8601(updated_at)}</lastmod>", else: ""

      "<url><loc>#{XML.escape(Sites.public_url(site) <> path)}</loc>#{lastmod}</url>"
    end
  end

  # When each category's list of articles last changed.
  defp newest_by_category(articles) do
    articles
    |> Enum.group_by(& &1.category.slug, & &1.updated_at)
    |> Map.new(fn {slug, times} -> {slug, latest(times)} end)
  end

  defp latest([]), do: nil
  defp latest(times), do: Enum.max(times, DateTime)

  defp send_xml(conn, root, entries, namespaces \\ "") do
    XML.send(conn, """
    <#{root} xmlns="#{@sitemaps}/0.9"#{namespaces}>
    #{Enum.join(entries, "\n")}
    </#{root}>
    """)
  end
end
