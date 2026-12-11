defmodule RNewsWeb.Site.PageHTML do
  @moduledoc "Templates for the public news sites."
  use RNewsWeb, :html

  import RNewsWeb.SiteComponents

  alias RNews.News.Article
  alias RNews.Sites.Category
  alias RNewsWeb.Site.Paths

  embed_templates "page_html/*"

  @doc "One block of an article's text. See `RNewsWeb.Site.Interlinks`."
  attr :block, :any, required: true
  attr :locale, :string, required: true

  def body_block(%{block: {:paragraph, parts}} = assigns) do
    assigns = assign(assigns, :parts, parts)

    ~H"""
    <p phx-no-format><%= for part <- @parts do %><.body_part part={part} locale={@locale} /><% end %></p>
    """
  end

  def body_block(%{block: {:read_also, article}} = assigns) do
    assigns = assign(assigns, :article, article)

    ~H"""
    <p class="border-s-4 border-(--site-accent) ps-4 font-sans text-base leading-6">
      <span class="block text-xs font-bold uppercase tracking-widest text-zinc-500 rtl:tracking-normal">
        {dgettext("site", "Read also")}
      </span>
      <a
        href={Paths.article_path(@locale, @article.slug)}
        class="font-semibold text-zinc-900 hover:underline"
      >
        {@article.title}
      </a>
    </p>
    """
  end

  defp body_part(%{part: {text, article}} = assigns) do
    assigns = assign(assigns, text: text, article: article)

    ~H"""
    <a
      href={Paths.article_path(@locale, @article.slug)}
      title={@article.title}
      class="underline decoration-(--site-accent) decoration-2 underline-offset-4 hover:text-(--site-accent)"
      phx-no-format
    >{@text}</a>
    """
  end

  defp body_part(assigns), do: ~H"{@part}"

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
