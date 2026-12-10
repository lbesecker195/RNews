defmodule RNewsWeb.BillingComponents do
  @moduledoc "Billing notices shown on the dashboard pages."
  use Phoenix.Component
  use RNewsWeb, :verified_routes

  import RNewsWeb.CoreComponents, only: [icon: 1]

  alias RNews.Billing

  @doc "Tells an account why its sections are not publishing, or that a payment failed."
  attr :user, :map, required: true

  def billing_notice(assigns) do
    assigns = assign(assigns, :kind, notice_kind(assigns.user))

    ~H"""
    <div
      :if={@kind == :paused}
      id="billing-notice"
      role="alert"
      class="alert flex flex-wrap items-center gap-3 border-warning/40 bg-warning/10 text-sm"
    >
      <.icon name="hero-pause-circle" class="size-5 text-warning" />
      <span class="flex-1">
        Your sections are paused: nothing is written until you subscribe.
      </span>
      <.link navigate={~p"/billing"} class="btn btn-sm btn-warning">See the plan</.link>
    </div>
    <div
      :if={@kind == :past_due}
      id="billing-notice"
      role="alert"
      class="alert flex flex-wrap items-center gap-3 border-error/40 bg-error/10 text-sm"
    >
      <.icon name="hero-credit-card" class="size-5 text-error" />
      <span class="flex-1">
        Stripe could not charge your card. Your sections keep publishing while it retries.
      </span>
      <.link navigate={~p"/billing"} class="btn btn-sm btn-error">Update your card</.link>
    </div>
    """
  end

  defp notice_kind(user) do
    cond do
      user.billing_exempt -> nil
      user.subscription_status == "past_due" -> :past_due
      Billing.publishing?(user) -> nil
      true -> :paused
    end
  end
end
