defmodule RNewsWeb.GuideLive.Index do
  @moduledoc """
  A site's guides written by hand: evergreen articles, each on its own topic
  page, with how far their translations are. Links to write a new one or edit
  one (`RNewsWeb.GuideLive.Form`).
  """
  use RNewsWeb, :live_view

  alias RNews.{Locales, Sites}
  alias RNews.News.Tags
  alias RNewsWeb.Site.Paths

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} wide>
      <.header>
        Guides
        <:subtitle>
          Evergreen articles for {@site.name}. Each has a page of its own, in the sitemap at once,
          and Claude translates it into the site's other languages.
        </:subtitle>
        <:actions>
          <.button navigate={~p"/sites/#{@site}"}>
            <.icon name="hero-arrow-left" /> {@site.name}
          </.button>
          <.button id="new-guide" variant="primary" navigate={~p"/sites/#{@site}/guides/new"}>
            <.icon name="hero-plus" /> New guide
          </.button>
        </:actions>
      </.header>

      <div
        :if={@guides == []}
        id="guides-empty"
        class="rounded-box border border-dashed border-base-300 p-10 text-center"
      >
        <.icon name="hero-document-text" class="size-10 text-base-content/30" />
        <h2 class="mt-3 font-semibold">No guides yet</h2>
        <p class="mx-auto mt-1 max-w-lg text-sm text-base-content/70">
          A guide is an article that stays true for years, like “Best Google Analytics Alternatives”.
          Write one here, or import a Markdown file. Its topic page goes live at once, and new
          articles about the topic link to it.
        </p>
        <.button
          variant="primary"
          navigate={~p"/sites/#{@site}/guides/new"}
          class="btn btn-primary mt-5"
        >
          Write the first guide
        </.button>
      </div>

      <ul
        :if={@guides != []}
        id="guides"
        class="divide-y divide-base-300 rounded-box border border-base-300"
      >
        <li
          :for={%{tag: tag, guide: guide, translated: translated} <- @guides}
          id={"guide-#{tag.id}"}
          class="group flex flex-col gap-3 p-4 transition-colors hover:bg-base-200/50 sm:flex-row sm:items-center sm:justify-between"
        >
          <div class="min-w-0">
            <.link
              navigate={~p"/sites/#{@site}/guides/#{tag.id}/edit"}
              class="font-serif text-lg font-semibold group-hover:underline"
            >
              {guide.title}
            </.link>
            <p class="mt-0.5 text-xs text-base-content/60">
              {tag.name} ·
              <a
                href={Sites.public_url(@site) <> Paths.tag_path(Locales.source(), tag.slug)}
                target="_blank"
                class="link"
              >
                /{tag.slug}
              </a>
              · {words(guide.body)} words · edited {relative_time(guide.updated_at)}
            </p>
          </div>
          <div class="flex flex-wrap items-center gap-1 sm:shrink-0 sm:justify-end">
            <span class="badge badge-sm badge-success font-mono uppercase" title="English">en</span>
            <span
              :for={locale <- @site.translation_locales}
              title={
                if(locale in translated,
                  do: Locales.english_name(locale),
                  else: "#{Locales.english_name(locale)}: waiting for translation"
                )
              }
              class={[
                "badge badge-sm font-mono uppercase",
                if(locale in translated, do: "badge-success", else: "badge-ghost")
              ]}
            >
              {locale}
            </span>
            <.link
              navigate={~p"/sites/#{@site}/guides/#{tag.id}/edit"}
              class="btn btn-ghost btn-xs ml-2"
            >
              <.icon name="hero-pencil-square" class="size-4" /> Edit
            </.link>
          </div>
        </li>
      </ul>
    </Layouts.app>
    """
  end

  @impl true
  def mount(%{"site_id" => site_id}, _session, socket) do
    site = Sites.get_site!(socket.assigns.current_scope, site_id)

    {:ok,
     socket
     |> assign(:page_title, "Guides · #{site.name}")
     |> assign(:site, site)
     |> assign(:guides, Tags.list_pinned(site))}
  end

  defp words(body), do: body |> String.split(~r/\s+/, trim: true) |> length()
end
