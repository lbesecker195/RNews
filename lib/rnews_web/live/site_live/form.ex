defmodule RNewsWeb.SiteLive.Form do
  @moduledoc "Create a news site or edit its branding, header, languages and domain."
  use RNewsWeb, :live_view

  alias RNews.{Billing, Locales, Repo, Sites}
  alias RNews.Accounts.User
  alias RNews.Sites.Site

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>
        {@page_title}
        <:subtitle>
          Your site's name, look and header menu. Categories always appear in the menu; extra links go after them.
        </:subtitle>
      </.header>

      <.form for={@form} id="site-form" phx-change="validate" phx-submit="save" class="space-y-2">
        <.input field={@form[:name]} type="text" label="Site name" placeholder="The Daily Circuit" />
        <.input
          field={@form[:tagline]}
          type="text"
          label="Tagline"
          placeholder="Technology news, every day"
        />
        <.input
          field={@form[:slug]}
          type="text"
          label={"Subdomain (#{@form[:slug].value || "your-site"}.#{Sites.sites_domain()})"}
        />

        <div class="grid grid-cols-[auto_1fr] items-end gap-4">
          <.input
            field={@form[:accent_color]}
            type="color"
            label="Accent color"
            class="h-10 w-16 cursor-pointer"
          />
          <.input
            field={@form[:logo_url]}
            type="url"
            label="Logo URL (optional)"
            placeholder="https://…/logo.svg"
          />
        </div>

        <.input
          field={@form[:header_links_text]}
          type="textarea"
          label="Extra header links, one per line as Label | URL (optional)"
          placeholder="About | /about\nShop | https://shop.example.com"
          rows="3"
        />

        <fieldset class="fieldset mb-2">
          <legend class="fieldset-legend">
            {if(@more_languages?,
              do: "Besides English, translate every article into up to #{@max_languages} languages",
              else: "Besides English, translate every article into"
            )}
          </legend>
          <input type="hidden" name="site[translation_locales][]" value="" />
          <div class="flex flex-wrap gap-x-5 gap-y-2">
            <label :for={locale <- Locales.translations()} class="label cursor-pointer gap-2">
              <input
                type="checkbox"
                class="checkbox checkbox-sm"
                name="site[translation_locales][]"
                value={locale}
                checked={locale in chosen_languages(@form)}
                disabled={
                  locale not in chosen_languages(@form) and
                    length(chosen_languages(@form)) >= @max_languages
                }
              />
              {Locales.english_name(locale)}
            </label>
          </div>
          <p
            :for={error <- Enum.map(@form[:translation_locales].errors, &translate_error/1)}
            id="languages-error"
            class="text-sm text-error"
          >
            {error}
          </p>
          <p :if={@more_languages?} id="languages-upgrade" class="text-sm text-base-content/70">
            All {length(Locales.translations())} come with <.link
              navigate={~p"/billing"}
              class="underline"
            >Enterprise</.link>.
          </p>
        </fieldset>

        <.input
          field={@form[:custom_domain]}
          type="text"
          label="Custom domain (optional)"
          placeholder="news.example.com"
        />
        <p class="-mt-1 mb-4 text-sm text-base-content/70">
          Add a <strong>CNAME</strong>
          record at your DNS provider pointing it to <code class="rounded bg-base-200 px-1">{(@form[:slug].value || "your-site") <> "." <> Sites.sites_domain()}</code>.
          It goes live within a few minutes of DNS updating.
        </p>

        <.input
          field={@form[:adsense_client]}
          type="text"
          label="Google AdSense publisher ID (optional)"
          placeholder="ca-pub-1234567890123456"
        />
        <p class="-mt-1 mb-4 text-sm text-base-content/70">
          Paste your ID or the whole AdSense code snippet. Every page of your site then loads AdSense; choose ad formats in your AdSense account.
        </p>

        <.input
          field={@form[:ga4_id]}
          type="text"
          label="Google Analytics measurement ID (optional)"
          placeholder="G-ABC123DEF4"
        />
        <p class="-mt-1 mb-4 text-sm text-base-content/70">
          Paste your ID or the whole Google tag. Besides page views, it reports how many seconds each page was on screen (<code>dwell_time</code>) and how far it was scrolled (<code>scroll_depth</code>).
        </p>

        <.input
          field={@form[:ssa_id]}
          type="text"
          label="SeriouslySimpleAnalytics account ID (optional)"
          placeholder="acct_abc123def4"
        />
        <p class="-mt-1 mb-4 text-sm text-base-content/70">
          Free website analytics, from <a
            href="https://seriouslysimpleanalytics.com/"
            target="_blank"
            class="underline"
          >SeriouslySimpleAnalytics.com</a>.
        </p>

        <footer class="flex gap-2">
          <.button phx-disable-with="Saving..." variant="primary">Save site</.button>
          <.button navigate={@return_to}>Cancel</.button>
        </footer>
      </.form>
    </Layouts.app>
    """
  end

  @impl true
  def mount(params, _session, socket) do
    most = Billing.limits(Repo.get!(User, socket.assigns.current_scope.user.id)).translations

    {:ok,
     socket
     |> assign(:max_languages, most)
     |> assign(:more_languages?, most < length(Locales.translations()))
     |> apply_action(socket.assigns.live_action, params)}
  end

  defp apply_action(socket, :new, _params) do
    # A plan with every language starts with all of them on.
    site =
      if socket.assigns.more_languages?,
        do: %Site{},
        else: %Site{translation_locales: Locales.translations()}

    socket
    |> assign(:page_title, "New news site")
    |> assign(:site, site)
    |> assign(:return_to, ~p"/dashboard")
    |> assign(:form, to_form(Sites.change_site(socket.assigns.current_scope, site)))
  end

  defp apply_action(socket, :edit, %{"id" => id}) do
    site = Sites.get_site!(socket.assigns.current_scope, id)

    socket
    |> assign(:page_title, "Site settings")
    |> assign(:site, site)
    |> assign(:return_to, ~p"/sites/#{site}")
    |> assign(:form, to_form(Sites.change_site(socket.assigns.current_scope, site)))
  end

  @impl true
  def handle_event("validate", %{"site" => params}, socket) do
    params = clean_locales(params)
    changeset = Sites.change_site(socket.assigns.current_scope, socket.assigns.site, params)
    {:noreply, assign(socket, form: to_form(changeset, action: :validate))}
  end

  def handle_event("save", %{"site" => params}, socket) do
    save(socket, socket.assigns.live_action, clean_locales(params))
  end

  defp save(socket, :new, params) do
    case Sites.create_site(socket.assigns.current_scope, params) do
      {:ok, site} ->
        {:noreply,
         socket
         |> put_flash(:info, "Site created. Now add your first category.")
         |> push_navigate(to: ~p"/sites/#{site}/categories/new")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp save(socket, :edit, params) do
    case Sites.update_site(socket.assigns.current_scope, socket.assigns.site, params) do
      {:ok, site} ->
        {:noreply,
         socket
         |> put_flash(:info, "Site saved.")
         |> push_navigate(to: ~p"/sites/#{site}")}

      {:error, %Ecto.Changeset{} = changeset} ->
        {:noreply, assign(socket, form: to_form(changeset))}
    end
  end

  defp chosen_languages(form), do: form[:translation_locales].value || []

  defp clean_locales(params) do
    Map.update(params, "translation_locales", [], &Enum.reject(&1, fn l -> l == "" end))
  end
end
