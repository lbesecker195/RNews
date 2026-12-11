defmodule RNewsWeb.DashboardLive do
  @moduledoc "The signed-in home: the user's news sites."
  use RNewsWeb, :live_view

  alias RNews.Sites

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} wide>
      <RNewsWeb.BillingComponents.billing_notice user={@current_scope.user} />
      <.header>
        Your news sites
        <:subtitle>
          Each site has its own categories, domain and twenty-four language editions.
        </:subtitle>
        <:actions>
          <.button variant="primary" navigate={~p"/sites/new"}>
            <.icon name="hero-plus" /> New site
          </.button>
        </:actions>
      </.header>

      <div
        :if={@sites == []}
        class="rounded-box border border-dashed border-base-300 p-12 text-center"
      >
        <.icon name="hero-newspaper" class="size-10 text-base-content/40" />
        <p class="mt-4 font-semibold">You have no news sites yet</p>
        <p class="mt-1 text-sm text-base-content/70">
          Create one, add a category with a few keywords, and the first article is written within minutes.
        </p>
        <.button navigate={~p"/sites/new"} class="btn btn-primary mt-6">Create your first site</.button>
      </div>

      <div class="grid gap-4 sm:grid-cols-2">
        <.link
          :for={%{site: site} = row <- @sites}
          id={"site-#{site.id}"}
          navigate={~p"/sites/#{site}"}
          class="card border border-base-300 bg-base-100 transition hover:border-primary"
        >
          <div class="card-body">
            <div class="flex items-center gap-3">
              <span class="size-3 rounded-full" style={"background: #{site.accent_color}"}></span>
              <h2 class="card-title font-serif">{site.name}</h2>
            </div>
            <p class="truncate text-sm text-base-content/60">
              {site.custom_domain || Sites.subdomain_host(site)}
            </p>
            <div class="mt-2 flex gap-6 text-sm">
              <span><strong>{row.categories}</strong> categories</span>
              <span><strong>{row.articles}</strong> articles</span>
            </div>
            <p :if={row.last_published_at} class="text-xs text-base-content/60">
              Last article {relative_time(row.last_published_at)}
            </p>
          </div>
        </.link>
      </div>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Dashboard")
     |> assign(:sites, Sites.list_sites_with_stats(socket.assigns.current_scope))}
  end
end
