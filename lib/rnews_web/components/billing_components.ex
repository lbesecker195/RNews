defmodule RNewsWeb.BillingComponents do
  @moduledoc "What each plan includes, and billing notices shown on the dashboard pages."
  use Phoenix.Component
  use RNewsWeb, :verified_routes

  import RNewsWeb.CoreComponents, only: [icon: 1]

  alias RNews.Billing

  @doc "What a plan includes, as a list of ticks. The numbers are `RNews.Billing.limits/1`."
  attr :plan, :string, required: true, values: ~w(standard enterprise)
  attr :class, :any, default: nil

  def plan_features(assigns) do
    assigns = assign(assigns, :features, features(assigns.plan, Billing.limits(assigns.plan)))

    ~H"""
    <ul class={["grid gap-2 text-sm", @class]}>
      <li :for={feature <- @features} class="flex items-start gap-2">
        <.icon name="hero-check" class="mt-0.5 size-4 shrink-0 text-success" />
        <span>{feature}</span>
      </li>
    </ul>
    """
  end

  defp features("standard", limits) do
    [
      "Up to #{limits.articles_per_day} new articles a day across your sections",
      "English, plus up to #{limits.translations} more languages you choose",
      "Articles of about #{limits.article_words} words",
      "Your own domain, with HTTPS",
      "A JSON API for your latest articles"
    ]
  end

  defp features("enterprise", limits) do
    [
      "Up to #{limits.articles_per_day} new articles a day, with sections that publish as often as every hour",
      "English, plus up to #{limits.translations} more languages",
      "Articles of up to #{delimited(limits.article_words)} words",
      "Everything in the standard plan"
    ]
  end

  defp delimited(n) when n >= 1_000,
    do: "#{div(n, 1_000)},#{n |> rem(1_000) |> Integer.to_string() |> String.pad_leading(3, "0")}"

  defp delimited(n), do: n

  @doc "Where to write to about Enterprise. Shows nothing without a contact address."
  attr :id, :string, required: true
  attr :class, :any, default: "btn btn-outline"

  def enterprise_link(assigns) do
    assigns = assign(assigns, :contact, Billing.enterprise_contact())

    ~H"""
    <.link
      :if={@contact}
      id={@id}
      href={"mailto:#{@contact}?subject=RNews%20Enterprise"}
      class={@class}
    >
      Ask about Enterprise
    </.link>
    """
  end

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
