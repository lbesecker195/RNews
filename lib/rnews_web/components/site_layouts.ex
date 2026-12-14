defmodule RNewsWeb.SiteLayouts do
  @moduledoc """
  The chrome of a customer's news site: masthead, the category menu (the
  site's own header links appended), language switcher and footer.
  """
  use RNewsWeb, :html

  alias RNews.Locales
  alias RNews.Sites.Category
  alias RNewsWeb.Site.{Paths, PoweredBy}

  embed_templates "site_layouts/*"

  # For the script that writes dates, in a language the browser may not know.
  defp date_names(locale, kind) do
    if names = Locales.date_names(locale), do: Enum.join(names[kind], "|")
  end

  attr :site, :map, required: true
  attr :locale, :string, required: true
  attr :categories, :list, required: true
  attr :current_category, :any, default: nil
  attr :is_home, :boolean, default: false
  attr :locale_paths, :map, required: true

  attr :page_path, :string,
    required: true,
    doc: "the page's canonical path; picks the footer's anchor text"

  attr :from_reporting?, :boolean,
    default: true,
    doc: "false for a page whose text has more in it than published reporting"

  slot :inner_block, required: true

  def site(assigns) do
    ~H"""
    <div class="min-h-screen flex flex-col">
      <main class="mx-auto w-full max-w-6xl flex-1 px-4 py-8">
        {render_slot(@inner_block)}
      </main>

      <footer class="border-t border-zinc-200 bg-zinc-50">
        <div class="mx-auto flex max-w-6xl flex-col gap-2 px-4 py-6 text-xs text-zinc-500 sm:flex-row sm:justify-between">
          <p>© {Date.utc_today().year} {@site.name}</p>
          <p :if={@from_reporting?}>
            {dgettext("site", "Every article is written from published reporting.")}
          </p>
        </div>
        <%!-- Our own news site and the one that sells RNews are kept separate. --%>
        <p
          :if={@site.slug != "www"}
          id="powered-by"
          class="mx-auto max-w-6xl border-t border-zinc-200 px-4 py-4 text-center text-xs text-zinc-500"
        >
          {dgettext("site", "Powered by:")}
          <a
            href={url(~p"/")}
            title="Rnews1.com"
            class="font-medium text-zinc-700 underline decoration-zinc-300 underline-offset-2 transition-colors hover:text-zinc-900 hover:decoration-(--site-accent)"
          >
            {PoweredBy.anchor_text(@site, @page_path)}
          </a>
        </p>
      </footer>

      <%!-- Last in the HTML, so search engines read the article before the menus;
      `order-first` shows it at the top of the page. --%>
      <div id="site-header" class="order-first">
        <div class="border-b border-zinc-200 bg-zinc-50">
          <div class="mx-auto flex max-w-6xl items-center justify-between gap-4 px-4 py-2 text-xs text-zinc-600">
            <time data-local="today" data-lang={Locales.html_lang(@locale)}></time>
            <nav aria-label={dgettext("site", "Language")}>
              <details id="language-menu" class="group relative">
                <summary class="flex cursor-pointer list-none items-center gap-1.5 rounded px-2 py-1 font-semibold text-zinc-900 transition-colors hover:bg-zinc-200 [&::-webkit-details-marker]:hidden">
                  <.icon name="hero-language" class="size-4" />
                  {Locales.native_name(@locale)}
                  <.icon
                    name="hero-chevron-down"
                    class="size-3 transition-transform group-open:rotate-180"
                  />
                </summary>
                <ul class="absolute end-0 z-20 mt-1 grid max-h-[70vh] w-80 max-w-[calc(100vw-2rem)] grid-cols-2 gap-0.5 overflow-y-auto rounded-md border border-zinc-200 bg-white p-2 text-sm shadow-lg">
                  <li :for={
                    {code, path} <-
                      Enum.sort_by(@locale_paths, fn {code, _} ->
                        Enum.find_index(Locales.all(), &(&1 == code))
                      end)
                  }>
                    <a
                      href={path}
                      hreflang={Locales.html_lang(code)}
                      lang={Locales.html_lang(code)}
                      class={[
                        "block rounded px-3 py-2 transition-colors hover:bg-zinc-100 hover:text-zinc-900",
                        code == @locale &&
                          "bg-zinc-100 font-semibold text-zinc-900 underline decoration-(--site-accent) decoration-2 underline-offset-4"
                      ]}
                      aria-current={code == @locale && "true"}
                    >
                      {Locales.native_name(code)}
                    </a>
                  </li>
                </ul>
              </details>
            </nav>
          </div>
        </div>

        <header class="border-b-4 border-double border-zinc-900">
          <div class="mx-auto max-w-6xl px-4 pt-8 pb-5 text-center">
            <%!-- The front page's H1. Like every page's, it links to its own page. --%>
            <.dynamic_tag tag_name={if(@is_home, do: "h1", else: "div")}>
              <a
                href={if(@is_home, do: "", else: Paths.home_path(@locale))}
                class="inline-flex flex-col items-center gap-3"
              >
                <img :if={@site.logo_url} src={@site.logo_url} alt="" class="h-14 w-auto" />
                <span class="font-serif text-4xl font-black tracking-tight text-zinc-900 sm:text-6xl">
                  {@site.name}
                </span>
              </a>
            </.dynamic_tag>
            <p :if={@site.tagline} class="mt-2 font-serif text-base italic text-zinc-600">
              {@site.tagline}
            </p>
          </div>
          <nav aria-label={dgettext("site", "Sections")} class="border-t border-zinc-200">
            <ul class="mx-auto flex max-w-6xl gap-1 overflow-x-auto px-4 text-sm font-semibold whitespace-nowrap sm:justify-center">
              <li>
                <a
                  href={Paths.home_path(@locale)}
                  class={nav_class(is_nil(@current_category) and @is_home)}
                >
                  {dgettext("site", "Home")}
                </a>
              </li>
              <li :for={category <- @categories}>
                <a
                  href={Paths.category_path(@locale, category.slug)}
                  class={nav_class(@current_category && @current_category.id == category.id)}
                >
                  {Category.localized_name(category, @locale)}
                </a>
              </li>
              <li :for={link <- @site.header_links}>
                <a href={link.url} class={nav_class(false)}>{link.label}</a>
              </li>
            </ul>
          </nav>
        </header>
      </div>
    </div>
    """
  end

  defp nav_class(active?) do
    [
      "inline-block border-b-2 px-3 py-3 transition-colors",
      if(active?,
        do: "border-(--site-accent) text-zinc-900",
        else: "border-transparent text-zinc-600 hover:text-zinc-900 hover:border-zinc-300"
      )
    ]
  end
end
