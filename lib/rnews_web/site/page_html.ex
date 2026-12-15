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
      <li :for={item <- @items}>{inline_html(item)}</li>
    </ul>
    """
  end

  def body_block(%{block: {:list, :ol, items}} = assigns) do
    assigns = assign(assigns, :items, items)

    ~H"""
    <ol class="list-decimal space-y-2 ps-6 marker:font-sans marker:text-zinc-500">
      <li :for={item <- @items}>{inline_html(item)}</li>
    </ol>
    """
  end

  def body_block(%{block: {:table, [header | rows]}} = assigns) do
    assigns = assign(assigns, header: header, rows: rows)

    ~H"""
    <div class="-mx-4 overflow-x-auto px-4 sm:mx-0 sm:px-0">
      <table class="w-full border-collapse font-sans text-base leading-6">
        <thead>
          <tr class="border-b-2 border-(--site-accent)">
            <th :for={cell <- @header} class="px-3 py-2 text-start align-bottom font-semibold">
              {inline_html(cell)}
            </th>
          </tr>
        </thead>
        <tbody>
          <tr :for={row <- @rows} class="border-b border-zinc-200 even:bg-zinc-50">
            <td :for={cell <- row} class="px-3 py-2 align-top text-zinc-700">
              {inline_html(cell)}
            </td>
          </tr>
        </tbody>
      </table>
    </div>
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

  defp body_part(assigns), do: ~H"{inline_html(@part)}"

  @link_class "underline decoration-(--site-accent) decoration-2 underline-offset-4 hover:text-(--site-accent)"

  # Text with Markdown's **bold**, *italics*, `code` and [links](https://...)
  # in it, as HTML.
  defp inline_html(text) do
    {:safe,
     Enum.map(inline_pieces(text), fn
       {:bold, bold} ->
         [~s(<strong class="font-semibold text-zinc-900">), escape(bold), "</strong>"]

       {:link, text, url} ->
         [~s(<a href="), escape(url), ~s(" class="#{@link_class}">), escape(text), "</a>"]

       {:code, code} ->
         [
           ~s(<code class="rounded bg-zinc-100 px-1 font-mono text-[0.9em]">),
           escape(code),
           "</code>"
         ]

       {:em, em} ->
         ["<em>", escape(em), "</em>"]

       text ->
         escape(text)
     end)}
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  # A \ before a character shows it as it is, as in Markdown.
  @inline ~r/(?<!\\)\*\*(?<bold>[^*]+)\*\*|(?<!\\)\[(?<text>[^\]]+)\]\((?<url>https?:\/\/[^)\s]+)\)|(?<!\\)`(?<code>[^`]+)`|(?<![\w*\\])\*(?<em>[^*\s][^*]*?)(?<!\\)\*(?![\w*])/

  @doc """
  A text's pieces: plain text, and `{:bold, text}`, `{:em, text}`,
  `{:code, text}` and `{:link, text, url}` for Markdown's `**bold**`,
  `*italics*`, `` `code` `` and `[links](https://...)`.
  """
  def inline_pieces(text) do
    @inline
    |> Regex.split(text, include_captures: true, trim: true)
    |> Enum.map(fn piece ->
      case Regex.named_captures(@inline, piece) do
        %{"bold" => bold} when bold != "" -> {:bold, unescape(bold)}
        %{"text" => text, "url" => url} when url != "" -> {:link, unescape(text), url}
        %{"code" => code} when code != "" -> {:code, code}
        %{"em" => em} when em != "" -> {:em, unescape(em)}
        _ -> unescape(piece)
      end
    end)
  end

  defp unescape(text), do: String.replace(text, ~r/\\([!-\/:-@\[-`{-~])/, "\\1")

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
