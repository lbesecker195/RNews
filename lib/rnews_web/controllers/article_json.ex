defmodule RNewsWeb.ArticleJSON do
  @moduledoc """
  The JSON shape of the article API, shared by the dashboard host
  (`/api/v1/sites/:site/categories/:category/articles`) and every news site
  (`/api/categories/:category/articles`).
  """

  alias RNews.News.Article
  alias RNews.Sites
  alias RNews.Sites.Category
  alias RNewsWeb.Site.Paths

  def articles(%{site: site, category: category, locale: locale, articles: articles}) do
    base = Sites.public_url(site)

    %{
      site: %{name: site.name, url: base},
      category: category(category, locale),
      locale: locale,
      count: length(articles),
      articles: Enum.map(articles, &article(&1, base, locale))
    }
  end

  def categories(%{site: site, categories: categories}) do
    %{
      site: %{name: site.name, url: Sites.public_url(site)},
      locales: Sites.locales(site),
      categories:
        Enum.map(categories, fn c ->
          %{
            slug: c.slug,
            name: c.name,
            names: Map.put(c.name_translations, "en", c.name),
            keywords: c.keywords,
            articles_url: Sites.public_url(site) <> Paths.articles_api_path(c.slug)
          }
        end)
    }
  end

  def error(%{message: message}), do: %{error: message}

  defp category(%Category{} = c, locale) do
    %{slug: c.slug, name: Category.localized_name(c, locale)}
  end

  defp article(%Article{} = a, base, locale) do
    %{
      id: a.id,
      slug: a.slug,
      url: base <> Paths.article_path(locale, a.slug),
      locale: a.locale,
      translated: a.translated?,
      title: a.title,
      summary: a.summary,
      body: a.body,
      paragraphs: Article.paragraphs(a),
      word_count: a.word_count,
      category: category(a.category, locale),
      published_at: a.published_at,
      source: %{name: a.source_name, title: a.source_title, url: a.source_url}
    }
  end
end
