defmodule RNewsWeb.Site.SitemapController do
  @moduledoc """
  sitemap.xml for a news site, with every language version of each page.

  The `hreflang` alternates are in each page's head instead of here: listing
  every language under every URL grows with the square of the languages, and
  would pass the 50 MB a sitemap may be.
  """
  use RNewsWeb, :controller

  alias RNews.{News, Sites}
  alias RNewsWeb.Site.Paths

  def index(conn, _params) do
    site = conn.assigns.current_site
    base = Sites.public_url(site)
    locales = Sites.locales(site)

    pages =
      [{&Paths.home_path/1, nil}] ++
        Enum.map(
          Sites.list_public_categories(site),
          &{fn l -> Paths.category_path(l, &1.slug) end, nil}
        ) ++
        Enum.map(
          News.list_for_sitemap(site),
          &{fn l -> Paths.article_path(l, &1.slug) end, &1.updated_at}
        )

    urls =
      for {path_fun, updated_at} <- pages, locale <- locales do
        lastmod =
          if updated_at, do: "<lastmod>#{DateTime.to_iso8601(updated_at)}</lastmod>", else: ""

        "<url><loc>#{escape(base <> path_fun.(locale))}</loc>#{lastmod}</url>"
      end

    xml = """
    <?xml version="1.0" encoding="UTF-8"?>
    <urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
    #{Enum.join(urls, "\n")}
    </urlset>
    """

    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, xml)
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()
end
