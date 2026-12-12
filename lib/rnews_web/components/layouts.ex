defmodule RNewsWeb.Layouts do
  @moduledoc """
  This module holds layouts and related functionality
  used by your application.
  """
  use RNewsWeb, :html

  # Embed all files in layouts/* within this module.
  # The default root.html.heex file contains the HTML
  # skeleton of your application, namely HTML headers
  # and other static content.
  embed_templates "layouts/*"

  # SeriouslySimpleAnalytics on the dashboard's host. It does not record what is
  # typed into forms, such as email addresses.
  defp ssa_id, do: Application.get_env(:rnews, :ssa_id)

  defp secret_address?(conn), do: is_map_key(conn.path_params, "token")

  @doc """
  Renders your app layout.

  This function is typically invoked from every template,
  and it often contains your application menu, sidebar,
  or similar.

  ## Examples

      <Layouts.app flash={@flash}>
        <h1>Content</h1>
      </Layouts.app>

  """
  attr :flash, :map, required: true, doc: "the map of flash messages"

  attr :current_scope, :map,
    default: nil,
    doc: "the current [scope](https://phoenix.hexdocs.pm/scopes.html)"

  slot :inner_block, required: true

  slot :nav, doc: "links in the header, on screens with room for them"

  attr :wide, :boolean, default: false, doc: "use the full dashboard width"
  attr :full, :boolean, default: false, doc: "let the page set its own widths and spacing"

  def app(assigns) do
    ~H"""
    <header class="navbar border-b border-base-300 px-4 sm:px-6 lg:px-8">
      <div class="flex-1">
        <a
          href={if @current_scope, do: ~p"/dashboard", else: ~p"/"}
          class="flex w-fit items-center gap-2"
        >
          <span class="grid size-8 place-items-center rounded bg-primary font-serif text-lg font-black text-primary-content">
            R
          </span>
          <span class="font-serif text-xl font-black tracking-tight">RNews</span>
        </a>
      </div>
      <div class="flex-none">
        <ul class="flex items-center gap-1 px-1 text-sm sm:gap-2">
          <li :if={@nav != []} class="mr-2 hidden items-center gap-1 lg:flex">{render_slot(@nav)}</li>
          <%= if @current_scope do %>
            <li class="hidden px-2 text-xs text-base-content/60 md:block">
              {@current_scope.user.email}
            </li>
            <li><.link navigate={~p"/dashboard"} class="btn btn-ghost btn-sm">Dashboard</.link></li>
            <li>
              <.link navigate={~p"/billing"} class="btn btn-ghost btn-sm">Billing</.link>
            </li>
            <li class="hidden sm:block">
              <.link navigate={~p"/users/settings"} class="btn btn-ghost btn-sm">Account</.link>
            </li>
            <li>
              <.link href={~p"/users/log-out"} method="delete" class="btn btn-ghost btn-sm">
                Log out
              </.link>
            </li>
          <% else %>
            <li><.link navigate={~p"/users/log-in"} class="btn btn-ghost btn-sm">Log in</.link></li>
            <li>
              <.link navigate={~p"/users/register"} class="btn btn-primary btn-sm">Start a site</.link>
            </li>
          <% end %>
          <%!-- A phone has no room for it, and follows its own setting. --%>
          <li class="hidden sm:block"><.theme_toggle /></li>
        </ul>
      </div>
    </header>

    <main :if={@full}>{render_slot(@inner_block)}</main>
    <main :if={!@full} class="px-4 py-10 sm:px-6 lg:px-8">
      <div class={["mx-auto space-y-4", if(@wide, do: "max-w-6xl", else: "max-w-2xl")]}>
        {render_slot(@inner_block)}
      </div>
    </main>

    <.flash_group flash={@flash} />
    """
  end

  @doc """
  Shows the flash group with standard titles and content.

  ## Examples

      <.flash_group flash={@flash} />
  """
  attr :flash, :map, required: true, doc: "the map of flash messages"
  attr :id, :string, default: "flash-group", doc: "the optional id of flash container"

  def flash_group(assigns) do
    ~H"""
    <div id={@id} aria-live="polite">
      <.flash kind={:info} flash={@flash} />
      <.flash kind={:error} flash={@flash} />

      <.flash
        id="client-error"
        kind={:error}
        title={gettext("We can't find the internet")}
        phx-disconnected={
          show(".phx-client-error #client-error")
          |> JS.remove_attribute("hidden", to: ".phx-client-error #client-error")
        }
        phx-connected={hide("#client-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>

      <.flash
        id="server-error"
        kind={:error}
        title={gettext("Something went wrong!")}
        phx-disconnected={
          show(".phx-server-error #server-error")
          |> JS.remove_attribute("hidden", to: ".phx-server-error #server-error")
        }
        phx-connected={hide("#server-error") |> JS.set_attribute({"hidden", ""})}
        hidden
      >
        {gettext("Attempting to reconnect")}
        <.icon name="hero-arrow-path" class="ml-1 size-3 motion-safe:animate-spin" />
      </.flash>
    </div>
    """
  end

  @doc """
  Provides dark vs light theme toggle based on themes defined in app.css.

  See <head> in root.html.heex which applies the theme before page load.
  """
  def theme_toggle(assigns) do
    ~H"""
    <div class="card relative flex flex-row items-center border-2 border-base-300 bg-base-300 rounded-full">
      <div class="absolute w-1/3 h-full rounded-full border-1 border-base-200 bg-base-100 brightness-200 left-0 [[data-theme=light]_&]:left-1/3 [[data-theme=dark]_&]:left-2/3 [[data-theme-source=system]_&]:!left-0 transition-[left]" />

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="system"
      >
        <.icon name="hero-computer-desktop-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="light"
      >
        <.icon name="hero-sun-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>

      <button
        class="flex p-2 cursor-pointer w-1/3"
        phx-click={JS.dispatch("phx:set-theme")}
        data-phx-theme="dark"
      >
        <.icon name="hero-moon-micro" class="size-4 opacity-75 hover:opacity-100" />
      </button>
    </div>
    """
  end
end
