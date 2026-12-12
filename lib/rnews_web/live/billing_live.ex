defmodule RNewsWeb.BillingLive do
  @moduledoc """
  The account's plan: what it includes, how much of it the sections use, and
  the way to subscribe (Stripe Checkout) or manage the subscription (Stripe's
  customer portal). Updates itself when Stripe's webhook changes the account.
  """
  use RNewsWeb, :live_view

  alias RNews.{Billing, Repo}
  alias RNews.Accounts.User

  import RNewsWeb.BillingComponents,
    only: [plan_features: 1, enterprise_pitch: 1, enterprise_link: 1]

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash} current_scope={@current_scope}>
      <.header>
        Billing
        <:subtitle>Billed monthly. Cancel any time from Stripe's billing page.</:subtitle>
      </.header>

      <section id="billing-plan" class="card border border-base-300 bg-base-100">
        <div class="card-body gap-6">
          <div class="flex items-start justify-between gap-4">
            <div>
              <p
                id="billing-plan-name"
                class="text-xs font-semibold uppercase tracking-wide text-base-content/60"
              >
                {if(@plan == "enterprise", do: "Enterprise", else: "RNews")}
              </p>
              <p
                :if={@price_label && @plan == "standard"}
                id="billing-price"
                class="mt-1 font-serif text-3xl font-black"
              >
                {@price_label}
              </p>
              <p id="billing-status-text" class="mt-2 text-sm text-base-content/70">
                {status_text(@user)}
              </p>
            </div>
            <span id="billing-status" class={["badge whitespace-nowrap", badge_class(@user)]}>
              {status_label(@user)}
            </span>
          </div>

          <div id="billing-usage">
            <div class="flex justify-between text-sm">
              <span class="font-medium">Scheduled articles a day</span>
              <span :if={@limit} class="tabular-nums text-base-content/70">
                {Billing.format_count(@used)} of {@limit}
              </span>
              <span :if={!@limit} class="tabular-nums text-base-content/70">
                {Billing.format_count(@used)}{if(@user.billing_exempt, do: ", no limit")}
              </span>
            </div>
            <progress
              :if={@limit}
              class="progress progress-primary mt-2 w-full"
              value={min(@used, @limit)}
              max={@limit}
            ></progress>
            <p class="mt-2 text-xs text-base-content/60">
              Each enabled section writes one article per interval: daily is 1 a day, every 6 hours is 4.
            </p>
          </div>

          <.plan_features :if={@plan == "standard"} class="sm:grid-cols-2" />
          <div
            :if={@user.plan == "enterprise"}
            id="billing-agreed"
            class="flex flex-wrap items-center gap-3 text-sm text-base-content/70"
          >
            <p>Your plan is the one we agreed with you. Write to us to change it.</p>
            <.enterprise_link id="billing-change-plan" class="btn btn-sm btn-outline" />
          </div>

          <div class="flex flex-wrap items-center gap-3">
            <%= cond do %>
              <% @user.billing_exempt -> %>
                <p class="text-sm text-base-content/70">
                  This account publishes without a subscription.
                </p>
              <% not @configured -> %>
                <p id="billing-unavailable" class="text-sm text-base-content/70">
                  Subscriptions are not open yet. Your sites and sections are saved and start publishing once you subscribe.
                </p>
              <% Billing.publishing?(@user) and @user.stripe_customer_id -> %>
                <.button id="billing-manage" phx-click="manage" phx-disable-with="Opening Stripe…">
                  <.icon name="hero-credit-card" /> Manage billing
                </.button>
                <span class="text-xs text-base-content/60">Change card, download invoices or cancel.</span>
              <% true -> %>
                <.button
                  id="billing-subscribe"
                  variant="primary"
                  phx-click="subscribe"
                  phx-disable-with="Opening Stripe…"
                >
                  Subscribe <span :if={@price_label}>· {@price_label}</span>
                </.button>
                <.button
                  :if={@user.stripe_customer_id}
                  id="billing-manage"
                  phx-click="manage"
                  phx-disable-with="Opening Stripe…"
                >
                  Invoices
                </.button>
            <% end %>
          </div>
        </div>
      </section>

      <section
        :if={@plan == "standard"}
        id="billing-enterprise"
        class="card border border-base-300 bg-base-100"
      >
        <div class="card-body gap-4">
          <div>
            <h2 class="font-serif text-xl font-black">Enterprise</h2>
            <.enterprise_pitch class="mt-1 text-sm" />
          </div>
          <div><.enterprise_link id="billing-enterprise-contact" /></div>
        </div>
      </section>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    user = Repo.get!(User, socket.assigns.current_scope.user.id)
    if connected?(socket), do: Billing.subscribe(user)

    {:ok,
     socket
     |> assign(:configured, Billing.configured?())
     |> assign(:price_label, Billing.price_label())
     |> assign_user(user)}
  end

  @impl true
  def handle_params(%{"checkout" => "success"}, _uri, socket) do
    message =
      if Billing.publishing?(socket.assigns.user),
        do: "You're subscribed. Your sections will publish on schedule.",
        else:
          "Thanks! Your subscription starts as soon as Stripe confirms the payment. This page updates on its own."

    {:noreply, put_flash(socket, :info, message)}
  end

  def handle_params(_params, _uri, socket), do: {:noreply, socket}

  @impl true
  def handle_event("subscribe", _params, socket) do
    socket.assigns.user |> Billing.subscribe_url(url(~p"/billing")) |> to_stripe(socket)
  end

  def handle_event("manage", _params, socket) do
    socket.assigns.user |> Billing.portal_url(url(~p"/billing")) |> to_stripe(socket)
  end

  @impl true
  def handle_info({:billing_updated, user}, socket) do
    socket = assign_user(socket, user)

    socket =
      if Billing.publishing?(user),
        do:
          put_flash(socket, :info, "You're subscribed. Your sections will publish on schedule."),
        else: socket

    {:noreply, socket}
  end

  defp to_stripe({:ok, url}, socket), do: {:noreply, redirect(socket, external: url)}

  defp to_stripe({:error, :not_configured}, socket),
    do: {:noreply, put_flash(socket, :error, "Subscriptions are not open yet.")}

  defp to_stripe({:error, _reason}, socket),
    do:
      {:noreply,
       put_flash(socket, :error, "Stripe could not be reached. Please try again in a minute.")}

  defp assign_user(socket, user) do
    plan = if Billing.enterprise?(user), do: "enterprise", else: "standard"

    socket
    |> assign(:user, user)
    |> assign(:plan, plan)
    # An Enterprise customer's terms are what we agreed, not a number here.
    |> assign(:limit, if(plan == "standard", do: Billing.limits(user).articles_per_day))
    |> assign(:used, Billing.scheduled_per_day(user.id))
  end

  defp status_label(%{billing_exempt: true}), do: "Included"

  defp status_label(%{subscription_status: status}) do
    case status do
      "active" -> "Active"
      "trialing" -> "Trial"
      "past_due" -> "Payment due"
      "incomplete" -> "Incomplete"
      s when s in ["canceled", "unpaid", "incomplete_expired"] -> "Ended"
      _ -> "Not subscribed"
    end
  end

  defp badge_class(user) do
    cond do
      user.billing_exempt -> "badge-ghost"
      user.subscription_status == "past_due" -> "badge-error"
      Billing.publishing?(user) -> "badge-success"
      true -> "badge-warning"
    end
  end

  defp status_text(%{billing_exempt: true}), do: "Your sites publish without a subscription."

  defp status_text(%{subscription_status: status, current_period_end: period_end}) do
    date = period_end && Calendar.strftime(period_end, "%B %-d, %Y")

    case status do
      "active" when date != nil ->
        "Renews on #{date}."

      "active" ->
        "Your sections publish on schedule."

      "trialing" when date != nil ->
        "Your free trial runs until #{date}."

      "trialing" ->
        "You're on a free trial."

      "past_due" ->
        "Stripe could not charge your card. Publishing continues while it retries; update your card to keep it going."

      "incomplete" ->
        "The first payment did not go through. Subscribe again to start publishing."

      s when s in ["canceled", "unpaid", "incomplete_expired"] ->
        "Your subscription has ended, so your sections are paused."

      _ ->
        "Your sites and sections are saved. Nothing is written until you subscribe."
    end
  end
end
