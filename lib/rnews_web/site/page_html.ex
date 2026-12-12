defmodule RNewsWeb.Site.PageHTML do
  @moduledoc "Templates for the public news sites."
  use RNewsWeb, :html

  import RNewsWeb.SiteComponents

  alias RNews.News.Article
  alias RNews.Sites.Category
  alias RNewsWeb.Site.Paths

  embed_templates "page_html/*"

  @doc "The picture at the top of an article or guide. See `RNewsWeb.Site.HeroImage`."
  attr :hero, :map, required: true

  def hero_image(assigns) do
    ~H"""
    <img
      id="hero"
      src={@hero.large}
      srcset={"#{@hero.small} 800w, #{@hero.large} 1600w"}
      sizes="(min-width: 48rem) 48rem, 100vw"
      width="1600"
      height="900"
      alt=""
      fetchpriority="high"
      class="mt-6 aspect-video w-full rounded-lg bg-zinc-100 object-cover"
    />
    """
  end

  @doc "One block of an article's text. See `RNewsWeb.Site.Interlinks`."
  attr :block, :any, required: true
  attr :locale, :string, required: true

  def body_block(%{block: {:paragraph, parts}} = assigns) do
    assigns = assign(assigns, :parts, parts)

    ~H"""
    <p phx-no-format><%= for part <- @parts do %><.body_part part={part} locale={@locale} /><% end %></p>
    """
  end

  def body_block(%{block: {:heading, text}} = assigns) do
    assigns = assign(assigns, :text, text)

    ~H"""
    <h2 class="pt-4 font-sans text-2xl font-bold leading-snug text-zinc-900">{@text}</h2>
    """
  end

  def body_block(%{block: {:list, :ul, items}} = assigns) do
    assigns = assign(assigns, :items, items)

    ~H"""
    <ul class="list-disc space-y-2 ps-6 marker:text-(--site-accent)">
      <li :for={item <- @items}>{item}</li>
    </ul>
    """
  end

  def body_block(%{block: {:list, :ol, items}} = assigns) do
    assigns = assign(assigns, :items, items)

    ~H"""
    <ol class="list-decimal space-y-2 ps-6 marker:font-sans marker:text-zinc-500">
      <li :for={item <- @items}>{item}</li>
    </ol>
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
        href={Paths.article_path(@locale, @article)}
        class="font-semibold text-zinc-900 hover:underline"
      >
        {@article.title}
      </a>
    </p>
    """
  end

  # A link to an article, or to the guide on a tag's page.
  defp body_part(%{part: {text, target}} = assigns) do
    path =
      case target do
        %{tag: slug} -> Paths.tag_path(assigns.locale, slug)
        article -> Paths.article_path(assigns.locale, article)
      end

    assigns = assign(assigns, text: text, path: path, title: target.title)

    ~H"""
    <a
      href={@path}
      title={@title}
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
        "publisher" => publisher(site)
      }

    json_ld(%{data: put_image(data, assigns.image)})
  end

  @doc "schema.org Article markup for the guide on a tag's page."
  def guide_json_ld(%{guide: guide, site: site, canonical_url: url, image: image}) do
    data = %{
      "@context" => "https://schema.org",
      "@type" => "Article",
      "headline" => guide.title,
      "description" => guide.summary,
      "inLanguage" => RNews.Locales.html_lang(guide.locale),
      "datePublished" => DateTime.to_iso8601(guide.inserted_at),
      "dateModified" => DateTime.to_iso8601(guide.updated_at),
      "mainEntityOfPage" => url,
      "author" => %{"@type" => "Organization", "name" => site.name},
      "publisher" => publisher(site)
    }

    json_ld(%{data: put_image(data, image)})
  end

  defp put_image(data, nil), do: data
  defp put_image(data, url), do: Map.put(data, "image", [url])

  defp publisher(%{name: name, logo_url: nil}), do: %{"@type" => "Organization", "name" => name}
  defp publisher(site), do: Map.put(publisher(%{site | logo_url: nil}), "logo", site.logo_url)

  defp json_ld(assigns) do
    ~H"""
    <script type="application/ld+json">
      <%= Phoenix.HTML.raw(Jason.encode!(@data, escape: :html_safe)) %>
    </script>
    """
  end
end
