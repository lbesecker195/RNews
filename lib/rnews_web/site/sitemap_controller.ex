defmodule RNewsWeb.Site.SitemapController do
  @moduledoc """
  What a news site has for search engines: robots.txt, its sitemaps, and the
  key that lets `RNews.IndexNow` send its new pages.

  `sitemap.xml` is an index of one sitemap per language, because a sitemap may
  hold at most 50,000 pages.

  The `hreflang` alternates are in each page's head instead of here: listing
  every language under every URL grows with the square of the languages, and
  would pass the 50 MB a sitemap may be.
  """
  use RNewsWeb, :controller

  alias RNews.{IndexNow, News, Sites}
  alias RNews.News.Tags
  alias RNewsWeb.Site.Paths

  @doc "Allows everything and names the sitemap, so search engines find it."
  def robots(conn, _params) do
    sitemap = Sites.public_url(conn.assigns.current_site) <> "/sitemap.xml"
    text(conn, "User-agent: *\nAllow: /\n\nSitemap: #{sitemap}\n")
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
      for locale <- Sites.locales(site) do
        "<sitemap><loc>#{escape(Sites.public_url(site) <> Paths.sitemap_path(locale))}</loc></sitemap>"
      end

    send_xml(conn, "sitemapindex", sitemaps)
  end

  def show(conn, %{"file" => file}) do
    site = conn.assigns.current_site
    locale = String.replace_suffix(file, ".xml", "")

    if locale in Sites.locales(site),
      do: send_xml(conn, "urlset", urls(site, locale)),
      else: send_resp(conn, 404, "")
  end

  defp urls(site, locale) do
    categories = Sites.list_public_categories(site)

    pages =
      [{Paths.home_path(locale), nil}] ++
        Enum.map(categories, &{Paths.category_path(locale, &1.slug), nil}) ++
        Enum.map(Tags.list_for_sitemap(site, locale), &{Paths.tag_path(locale, &1.slug), nil}) ++
        Enum.map(
          News.list_for_sitemap(site, locale),
          &{Paths.article_path(locale, &1), &1.updated_at}
        )

    for {path, updated_at} <- pages do
      lastmod =
        if updated_at, do: "<lastmod>#{DateTime.to_iso8601(updated_at)}</lastmod>", else: ""

      "<url><loc>#{escape(Sites.public_url(site) <> path)}</loc>#{lastmod}</url>"
    end
  end

  defp send_xml(conn, root, entries) do
    xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <#{root} xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    #{Enum.join(entries, "\n")}
    </#{root}>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, xml)
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
