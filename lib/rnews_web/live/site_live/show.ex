defmodule RNewsWeb.SiteLive.Show do
  @moduledoc """
  One news site: its addresses and DNS status, its categories (with run
  status and a "Generate now" button), recent articles with translation
  progress, and the JSON API endpoints. Updates live as jobs finish.
  """
  use RNewsWeb, :live_view

  alias RNews.{Locales, News, Sites}
  alias RNews.Workers.GenerateArticle
  alias RNewsWeb.Site.Paths

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope} wide>
      <RNewsWeb.BillingComponents.billing_notice user={@current_scope.user} />
      <.header>
        <span class="inline-flex items-center gap-3">
          <span class="size-3 rounded-full" style={"background: #{@site.accent_color}"}></span>
          <span class="font-serif">{@site.name}</span>
        </span>
        <:subtitle>{@site.tagline}</:subtitle>
        <:actions>
          <a href={Sites.subdomain_url(@site)} target="_blank" class="btn btn-soft">
            <.icon name="hero-arrow-top-right-on-square" /> View site
          </a>
          <.button id="site-guides" navigate={~p"/sites/#{@site}/guides"}>
            <.icon name="hero-document-text" /> Guides
          </.button>
          <.button navigate={~p"/sites/#{@site}/settings"}>
            <.icon name="hero-cog-6-tooth" /> Settings
          </.button>
        </:actions>
      </.header>

      <div class="grid gap-4 md:grid-cols-2">
        <div class="rounded-box border border-base-300 p-5">
          <h2 class="font-semibold">Addresses</h2>
          <dl class="mt-3 space-y-3 text-sm">
            <div>
              <dt class="text-base-content/60">Subdomain</dt>
              <dd>
                <a href={Sites.subdomain_url(@site)} target="_blank" class="link">{Sites.subdomain_host(
                  @site
                )}</a>
              </dd>
            </div>
            <div>
              <dt class="text-base-content/60">Custom domain</dt>
              <dd :if={is_nil(@site.custom_domain)}>
                <.link navigate={~p"/sites/#{@site}/settings"} class="link">Add news.yourdomain.com</.link>
              </dd>
              <dd :if={@site.custom_domain} class="flex flex-wrap items-center gap-2">
                <span class="font-medium">{@site.custom_domain}</span>
                <span :if={@site.domain_verified_at} class="badge badge-success badge-sm">verified</span>
                <span :if={!@site.domain_verified_at} class="badge badge-warning badge-sm">waiting for DNS</span>
                <.button
                  :if={!@site.domain_verified_at}
                  phx-click="verify_domain"
                  class="btn btn-soft btn-primary btn-xs"
                >
                  Check DNS
                </.button>
              </dd>
              <dd
                :if={@site.custom_domain && !@site.domain_verified_at}
                class="mt-2 text-base-content/70"
              >
                Create a CNAME record:
                <code class="rounded bg-base-200 px-1">{@site.custom_domain}</code>
                → <code class="rounded bg-base-200 px-1">{Sites.cname_target(@site)}</code>
              </dd>
            </div>
            <div>
              <dt class="text-base-content/60">Languages</dt>
              <dd>{Enum.map_join(Sites.locales(@site), ", ", &Locales.english_name/1)}</dd>
            </div>
          </dl>
        </div>

        <div class="rounded-box border border-base-300 p-5">
          <h2 class="font-semibold">JSON API</h2>
          <p class="mt-1 text-sm text-base-content/70">
            Newest articles in a category. <code>limit</code>
            is 1–{News.max_limit()}, <code>locale</code>
            one of {Enum.join(
              Sites.locales(@site),
              ", "
            )}.
          </p>
          <div :if={@categories == []} class="mt-3 text-sm text-base-content/60">
            Add a category to get its endpoint.
          </div>
          <div :for={category <- Enum.take(@categories, 3)} class="mt-3">
            <p class="text-xs font-semibold text-base-content/60">{category.name}</p>
            <code class="block overflow-x-auto rounded bg-base-200 px-2 py-1 text-xs whitespace-nowrap">
              GET {Sites.public_url(@site)}{Paths.articles_api_path(category.slug)}?limit=10&locale=en
            </code>
          </div>
          <p :if={@categories != []} class="mt-3 text-xs text-base-content/60">
            Also on this host:
            <code>{url(~p"/api/v1/sites/#{@site.slug}/categories/#{hd(@categories).slug}/articles")}</code>
          </p>
        </div>
      </div>

      <section class="mt-8">
        <div class="flex items-center justify-between">
          <h2 class="text-lg font-semibold">Categories</h2>
          <.button variant="primary" navigate={~p"/sites/#{@site}/categories/new"}>
            <.icon name="hero-plus" /> Add category
          </.button>
        </div>

        <div
          :if={@categories == []}
          class="mt-4 rounded-box border border-dashed border-base-300 p-8 text-center text-sm"
        >
          Categories are the sections of your site, like “Electric Vehicles” or “Local Politics”.
          Each one has keywords RNews searches Google News for.
        </div>

        <div :if={@categories != []} class="mt-4 overflow-x-auto">
          <table class="table">
            <thead>
              <tr>
                <th>Category</th>
                <th>Keywords</th>
                <th>Window</th>
                <th>Every</th>
                <th>Last run</th>
                <th></th>
              </tr>
            </thead>
            <tbody>
              <tr :for={category <- @categories} id={"category-#{category.id}"}>
                <td>
                  <div class="font-medium">{category.name}</div>
                  <p
                    :if={category.description}
                    class="mt-0.5 max-w-56 text-xs text-base-content/60"
                  >
                    {category.description}
                  </p>
                  <div :if={!category.enabled} class="badge badge-ghost badge-sm">paused</div>
                </td>
                <td class="max-w-xs">
                  <span
                    :for={keyword <- category.keywords}
                    class="badge badge-outline badge-sm mr-1 mb-1"
                  >
                    {keyword}
                  </span>
                </td>
                <td class="whitespace-nowrap">{hours_label(category.lookback_hours)}</td>
                <td class="whitespace-nowrap">{hours_label(category.interval_hours)}</td>
                <td class="max-w-xs text-sm">
                  <.run_status category={category} running={MapSet.member?(@running, category.id)} />
                </td>
                <td class="whitespace-nowrap text-right">
                  <.button
                    phx-click="generate"
                    phx-value-id={category.id}
                    class="btn btn-soft btn-primary btn-xs"
                    disabled={MapSet.member?(@running, category.id)}
                  >
                    Generate now
                  </.button>
                  <.link
                    navigate={~p"/sites/#{@site}/categories/#{category}/edit"}
                    class="btn btn-ghost btn-xs"
                  >
                    Edit
                  </.link>
                </td>
              </tr>
            </tbody>
          </table>
        </div>
      </section>

      <section class="mt-10">
        <h2 class="text-lg font-semibold">Recent articles</h2>
        <p :if={@articles == []} class="mt-3 text-sm text-base-content/60">
          No articles yet. Press “Generate now” on a category, or wait for the schedule.
        </p>
        <ul :if={@articles != []} class="mt-3 divide-y divide-base-300">
          <li
            :for={article <- @articles}
            id={"article-#{article.id}"}
            class="flex flex-col gap-2 py-4 sm:flex-row sm:items-start sm:justify-between"
          >
            <div class="min-w-0">
              <a
                href={Sites.subdomain_url(@site) <> Paths.article_path("en", article)}
                target="_blank"
                class="font-serif font-semibold hover:underline"
              >
                {article.title}
              </a>
              <p class="mt-1 text-xs text-base-content/60">
                {article.category.name} · {relative_time(article.published_at)} · {article.word_count} words
                <span :if={article.source_name}>
                  · from
                  <a
                    :if={article.source_url}
                    href={article.source_url}
                    target="_blank"
                    rel="noopener"
                    class="link"
                  >
                    {article.source_name}
                  </a>
                  <span :if={!article.source_url}>{article.source_name}</span>
                </span>
                · covered by {article.coverage_count} outlet(s)
              </p>
              <details class="mt-1 text-xs">
                <summary class="cursor-pointer text-base-content/60">
                  {length(article.facts)} facts used
                </summary>
                <ol class="mt-2 list-decimal space-y-1 pl-5 text-base-content/80">
                  <li :for={fact <- article.facts}>{fact}</li>
                </ol>
              </details>
            </div>
            <div class="flex flex-wrap items-center gap-1 sm:max-w-64 sm:shrink-0 sm:justify-end">
              <span
                :for={locale <- @site.translation_locales}
                title={Locales.english_name(locale)}
                class={[
                  "badge badge-sm font-mono uppercase",
                  if(Enum.any?(article.translations, &(&1.locale == locale)),
                    do: "badge-success",
                    else: "badge-ghost"
                  )
                ]}
              >
                {locale}
              </span>
              <.button
                phx-click="delete_article"
                phx-value-id={article.id}
                data-confirm="Delete this article and its translations?"
                class="btn btn-ghost btn-xs"
                aria-label="Delete article"
              >
                <.icon name="hero-trash" class="size-4" />
              </.button>
            </div>
          </li>
        </ul>
      </section>
    </Layouts.app>
    """
  end

  attr :category, :map, required: true
  attr :running, :boolean, required: true

  defp run_status(assigns) do
    ~H"""
    <span :if={@running} class="inline-flex items-center gap-2 text-info">
      <span class="loading loading-spinner loading-xs"></span> Writing…
    </span>
    <div :if={!@running}>
      <span :if={is_nil(@category.last_run_at)} class="text-base-content/60">
        Not run yet · {next_run_label(@category.next_run_at)}
      </span>
      <span :if={@category.last_run_at}>
        <span class={status_class(@category.last_status)}>{status_label(@category.last_status)}</span>
        <span class="text-base-content/60">{relative_time(@category.last_run_at)}</span>
      </span>
      <p
        :if={@category.last_error && @category.last_status != "ok"}
        class="mt-1 text-xs text-base-content/60 line-clamp-2"
        title={@category.last_error}
      >
        {@category.last_error}
      </p>
    </div>
    """
  end

  @impl true
  def mount(%{"id" => id}, _session, socket) do
    site = Sites.get_site!(socket.assigns.current_scope, id)
    if connected?(socket), do: Sites.subscribe_site(site)

    {:ok,
     socket
     |> assign(:page_title, site.name)
     |> assign(:site, site)
     |> assign(:running, MapSet.new())
     |> load()}
  end

  defp load(socket) do
    site = socket.assigns.site

    socket
    |> assign(:categories, Sites.list_categories(site))
    |> assign(:articles, News.list_site_articles(site))
  end

  @impl true
  def handle_event("generate", %{"id" => id}, socket) do
    category = Sites.get_category!(socket.assigns.site, id)

    case RNews.Billing.manual_run(socket.assigns.current_scope.user, category) do
      :ok ->
        enqueue(socket, category)

      {:error, :not_subscribed} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "Sections publish once you subscribe. See Billing for the plan."
         )}

      {:error, {:too_soon, ready_at}} ->
        {:noreply,
         put_flash(
           socket,
           :error,
           "#{category.name} ran recently. Your plan allows one run per interval; the next is #{relative_time(ready_at)}."
         )}
    end
  end

  def handle_event("verify_domain", _params, socket) do
    case Sites.verify_domain(socket.assigns.current_scope, socket.assigns.site) do
      {:ok, site} ->
        {:noreply,
         socket |> assign(:site, site) |> put_flash(:info, "#{site.custom_domain} is live.")}

      {:error, message} ->
        {:noreply, put_flash(socket, :error, message)}
    end
  end

  def handle_event("delete_article", %{"id" => id}, socket) do
    {:ok, _} = News.delete_article(socket.assigns.site, id)
    {:noreply, socket |> assign(:articles, News.list_site_articles(socket.assigns.site))}
  end

  @impl true
  def handle_info({:generation_started, category_id}, socket) do
    {:noreply, update(socket, :running, &MapSet.put(&1, category_id))}
  end

  def handle_info({:category_changed, category}, socket) do
    running =
      if category.last_status in ["ok", "skipped", "error", "paused"] and category.last_run_at,
        do: MapSet.delete(socket.assigns.running, category.id),
        else: socket.assigns.running

    {:noreply, socket |> assign(:running, running) |> load()}
  end

  def handle_info(_message, socket), do: {:noreply, load(socket)}

  defp hours_label(hours) when rem(hours, 24) == 0 and hours >= 24 do
    days = div(hours, 24)
    if days == 1, do: "1 day", else: "#{days} days"
  end

  defp hours_label(1), do: "1 hour"
  defp hours_label(hours), do: "#{hours} hours"

  defp next_run_label(next_run_at) do
    if is_nil(next_run_at) or DateTime.compare(next_run_at, DateTime.utc_now()) != :gt,
      do: "starts within 5 minutes",
      else: "next #{relative_time(next_run_at)}"
  end

  defp enqueue(socket, category) do
    case GenerateArticle.enqueue(category) do
      {:ok, %Oban.Job{conflict?: true}} ->
        {:noreply, put_flash(socket, :info, "#{category.name} is already being written.")}

      {:ok, _job} ->
        {:noreply,
         socket
         |> update(:running, &MapSet.put(&1, category.id))
         |> put_flash(
           :info,
           "Writing a new #{category.name} article. This takes a minute or two."
         )}

      {:error, _} ->
        {:noreply, put_flash(socket, :error, "Could not queue the article.")}
    end
  end

  defp status_label("ok"), do: "Published"
  defp status_label("skipped"), do: "Nothing new"
  defp status_label("retrying"), do: "Retrying"
  defp status_label("error"), do: "Failed"
  defp status_label("paused"), do: "Paused: no subscription"
  defp status_label(other), do: other

  defp status_class("ok"), do: "font-medium text-success"
  defp status_class("error"), do: "font-medium text-error"
  defp status_class("retrying"), do: "font-medium text-warning"
  defp status_class("paused"), do: "font-medium text-warning"
  defp status_class(_), do: "font-medium"
end
