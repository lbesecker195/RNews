defmodule RNewsWeb.Site.FeedController do
  @moduledoc """
  The RSS feeds of a news site: the newest articles of the whole site or of one
  category, in each of its languages. Each page names its feed in its head.
  """
  use RNewsWeb, :controller

  alias RNews.{Locales, News, Sites}
  alias RNews.Sites.Category
  alias RNewsWeb.Site.{Paths, XML}

  @articles 30

  def show(conn, params) do
    site = conn.assigns.current_site
    locale = params["locale"] || Locales.source()
    category = params["category"] && Sites.get_public_category(site, params["category"])

    if locale in Sites.locales(site) and (category || is_nil(params["category"])),
      do: XML.send(conn, feed(site, locale, category)),
      else: send_resp(conn, 404, "")
  end

  defp feed(site, locale, category) do
    base = Sites.public_url(site)

    articles =
      News.list_recent(site,
        locale: locale,
        translated_only: true,
        category: category,
        limit: @articles
      )

    {title, page, feed} =
      if category do
        name = Category.localized_name(category, locale)

        {"#{name} · #{site.name}", Paths.category_path(locale, category.slug),
         Paths.rss_path(locale, category.slug)}
      else
        {site.name, Paths.home_path(locale), Paths.rss_path(locale)}
      end

    """
    <rss version="2.0" xmlns:atom="http://www.w3.org/2005/Atom">
    <channel>
    <title>#{XML.escape(title)}</title>
    <link>#{XML.escape(base <> page)}</link>
    <atom:link href="#{XML.escape(base <> feed)}" rel="self" type="application/rss+xml"/>
    <description>#{XML.escape(site.tagline || site.name)}</description>
    <language>#{Locales.html_lang(locale)}</language>
    #{Enum.map_join(articles, "\n", &item(&1, locale, base))}
    </channel>
    </rss>
    """
  end

  defp item(article, locale, base) do
    url = XML.escape(base <> Paths.article_path(locale, article))

    "<item><title>#{XML.escape(article.title)}</title><link>#{url}</link>" <>
      ~s(<guid isPermaLink="true">#{url}</guid>) <>
      "<pubDate>#{Calendar.strftime(article.published_at, "%a, %d %b %Y %H:%M:%S GMT")}</pubDate>" <>
      "<category>#{XML.escape(Category.localized_name(article.category, locale))}</category>" <>
      "<description>#{XML.escape(article.summary)}</description></item>"
  end
end
