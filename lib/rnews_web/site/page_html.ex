defmodule RNewsWeb.Site.PageHTML do
  @moduledoc "Templates for the public news sites."
  use RNewsWeb, :html

  import RNewsWeb.SiteComponents

  alias RNews.News.Article
  alias RNews.Sites.Category
  alias RNewsWeb.Site.Paths

  embed_templates "page_html/*"

  @doc "schema.org NewsArticle markup for search engines."
  def article_json_ld(assigns) do
    %{article: article, site: site, canonical_url: url} = assigns

    data =
      %{
        "@context" => "https://schema.org",
        "@type" => "NewsArticle",
        "headline" => article.title,
        "description" => article.summary,
        "inLanguage" => RNews.Locales.html_lang(article.locale),
        "datePublished" => DateTime.to_iso8601(article.published_at),
        "dateModified" => DateTime.to_iso8601(article.updated_at),
        "articleSection" => Category.localized_name(article.category, assigns.locale),
        "mainEntityOfPage" => url,
        "author" => %{"@type" => "Organization", "name" => site.name},
        "publisher" =>
          %{"@type" => "Organization", "name" => site.name}
          |> then(&if(site.logo_url, do: Map.put(&1, "logo", site.logo_url), else: &1))
      }
      |> then(&if(article.source_url, do: Map.put(&1, "isBasedOn", article.source_url), else: &1))

    assigns = assign(assigns, :json, Jason.encode!(data, escape: :html_safe))

    ~H"""
    <script type="application/ld+json">
      <%= Phoenix.HTML.raw(@json) %>
    </script>
    """
  end
end
