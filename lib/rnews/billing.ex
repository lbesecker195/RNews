defmodule RNews.Billing do
  @moduledoc """
  Subscriptions. There is one plan, billed monthly through Stripe
  (`RNews.Billing.Stripe`). An active subscription lets an account's sections
  publish, up to `articles_per_day/0` scheduled articles a day across all of
  its sections.

  Without one nothing is written, so nothing is spent on Claude: the scheduler
  skips the account's sections and "Generate now" is refused. Accounts marked
  `billing_exempt` (the owner's own) publish with no subscription and no limit.

  Stripe is the source of truth. The webhook (`handle_event/1`) re-reads the
  subscription from Stripe rather than trusting the event body, so events that
  arrive late or out of order still leave the account in Stripe's current state.

  The Stripe account is shared with other apps (CSuiteFinder), and Stripe sends
  every endpoint every event, so only checkouts and subscriptions tagged
  `metadata.app = "rnews"` (or on RNews's price) are acted on; the rest are
  ignored with a 200.
  """

  import Ecto.Query
  import Ecto.Changeset, only: [get_field: 2, changed?: 2, add_error: 4]

  require Logger

  alias RNews.Accounts.User
  alias RNews.Billing.Stripe
  alias RNews.Repo
  alias RNews.Sites.{Category, Site}

  # past_due keeps publishing while Stripe retries the card; Stripe moves the
  # subscription to canceled or unpaid if the retries fail.
  @publishing ~w(active trialing past_due)

  def configured?, do: Stripe.configured?()
  def price_label, do: config(:price_label)
  def articles_per_day, do: config(:articles_per_day) || 10
  def publishing_statuses, do: @publishing

  @doc "Whether the account's sections may publish."
  def publishing?(%User{billing_exempt: true}), do: true
  def publishing?(%User{subscription_status: status}), do: status in @publishing

  @doc "The account that owns a category's site."
  def owner(%Category{site_id: site_id}) do
    from(u in User, join: s in Site, on: s.user_id == u.id, where: s.id == ^site_id)
    |> Repo.one!()
  end

  def subscribe(%User{id: id}), do: Phoenix.PubSub.subscribe(RNews.PubSub, topic(id))

  defp topic(user_id), do: "user:#{user_id}:billing"

  ## The plan's allowance

  @doc "Scheduled articles a day across a user's enabled sections."
  def scheduled_per_day(user_id, except_category_id \\ nil) do
    from(c in Category,
      join: s in Site,
      on: s.id == c.site_id,
      where: s.user_id == ^user_id and c.enabled,
      select: c.interval_hours
    )
    |> then(fn q ->
      if except_category_id, do: where(q, [c], c.id != ^except_category_id), else: q
    end)
    |> Repo.all()
    |> Enum.map(&(24 / &1))
    |> Enum.sum()
  end

  @doc """
  Adds an error to a category changeset whose schedule would take the account
  past its plan's articles a day. Checked only when a section is added, turned
  on or made more frequent, so an account over a lowered limit can still edit
  everything else.
  """
  def validate_allowance(%Ecto.Changeset{valid?: true} = changeset, user_id) do
    adds_load? =
      get_field(changeset, :enabled) &&
        (is_nil(changeset.data.id) or changed?(changeset, :enabled) or
           changed?(changeset, :interval_hours))

    with true <- adds_load?,
         %User{billing_exempt: false} <- Repo.get(User, user_id) do
      total =
        scheduled_per_day(user_id, changeset.data.id) +
          24 / get_field(changeset, :interval_hours)

      if total > articles_per_day() + 0.001 do
        add_error(
          changeset,
          :interval_hours,
          "would make %{total} articles a day across your sections, and your plan includes %{limit}. Write less often or pause another section",
          total: format_count(total),
          limit: articles_per_day()
        )
      else
        changeset
      end
    else
      _ -> changeset
    end
  end

  def validate_allowance(changeset, _user_id), do: changeset

  def format_count(n) when is_float(n) do
    if n == Float.round(n), do: trunc(n), else: Float.round(n, 1)
  end

  def format_count(n), do: n

  @doc """
  Whether "Generate now" may run a section: the account must be publishing,
  and (unless exempt) the section's interval must have passed since its last
  run, so a manual run never costs more than the schedule allows.
  """
  def manual_run(%User{id: id}, %Category{} = category, now \\ DateTime.utc_now(:second)) do
    user = Repo.get!(User, id)

    cond do
      not publishing?(user) ->
        {:error, :not_subscribed}

      user.billing_exempt or is_nil(category.last_run_at) ->
        :ok

      true ->
        ready_at = DateTime.add(category.last_run_at, category.interval_hours, :hour)
        if DateTime.compare(ready_at, now) == :gt, do: {:error, {:too_soon, ready_at}}, else: :ok
    end
  end

  ## Checkout and the customer portal

  @doc "Where to send the user to subscribe: Stripe Checkout, or the portal if already subscribed."
  def subscribe_url(%User{id: id}, return_url) do
    user = Repo.get!(User, id)

    cond do
      not configured?() ->
        {:error, :not_configured}

      publishing?(user) and user.stripe_customer_id ->
        Stripe.create_portal_session(user, return_url)

      true ->
        Stripe.create_checkout_session(user, return_url <> "?checkout=success", return_url)
    end
  end

  def portal_url(%User{id: id}, return_url) do
    if configured?(),
      do: Stripe.create_portal_session(Repo.get!(User, id), return_url),
      else: {:error, :not_configured}
  end

  ## Webhooks

  @doc """
  Applies one verified Stripe event. Returns `{:ok, user}`, `:ignored`, or
  `{:error, reason}` when Stripe could not be read, so the webhook answers 500
  and Stripe retries.
  """
  def handle_event(%{
        "type" => "checkout.session.completed",
        "data" => %{"object" => %{"mode" => "subscription"} = session}
      }) do
    with true <- get_in(session, ["metadata", "app"]) == Stripe.app_tag() || nil,
         %User{} = user <- user_by_reference(session["client_reference_id"]),
         {:ok, _user} <- link_customer(user, session["customer"]),
         id when is_binary(id) <- session["subscription"] do
      sync_subscription(id)
    else
      nil -> :ignored
      {:error, reason} -> {:error, reason}
    end
  end

  # Another app's subscription is skipped on the event itself, without a call
  # to Stripe: whether a subscription is RNews's never changes.
  def handle_event(%{
        "type" => "customer.subscription." <> _,
        "data" => %{"object" => %{"id" => id} = subscription}
      }) do
    if ours?(subscription), do: sync_subscription(id), else: :ignored
  end

  def handle_event(_event), do: :ignored

  @doc "Whether a Stripe subscription is an RNews one: tagged as RNews's, or on RNews's price."
  def ours?(subscription) do
    price = Stripe.price_id()

    get_in(subscription, ["metadata", "app"]) == Stripe.app_tag() or
      (is_binary(price) and
         Enum.any?(get_in(subscription, ["items", "data"]) || [], fn item ->
           get_in(item, ["price", "id"]) == price
         end))
  end

  defp sync_subscription(id) do
    with {:ok, subscription} <- Stripe.get_subscription(id) do
      case ours?(subscription) && user_for(subscription) do
        false ->
          :ignored

        nil ->
          Logger.warning("Stripe subscription #{id} matches no RNews account")
          :ignored

        user ->
          apply_subscription(user, subscription)
      end
    end
  end

  defp user_for(%{"customer" => customer} = subscription) do
    Repo.get_by(User, stripe_customer_id: customer) ||
      with %User{} = user <- user_by_reference(get_in(subscription, ["metadata", "user_id"])),
           {:ok, user} <- link_customer(user, customer) do
        user
      else
        _ -> nil
      end
  end

  # A user can have an old, canceled subscription next to a new one. An event
  # for the old one must not overwrite the live one.
  defp apply_subscription(user, %{"id" => id, "status" => status} = subscription) do
    if user.subscription_id in [nil, id] or status in @publishing or
         user.subscription_status not in @publishing do
      user
      |> Ecto.Changeset.change(
        subscription_id: id,
        subscription_status: status,
        current_period_end: period_end(subscription)
      )
      |> Repo.update()
      |> tap(fn
        {:ok, user} ->
          Phoenix.PubSub.broadcast(RNews.PubSub, topic(user.id), {:billing_updated, user})

        _ ->
          :ok
      end)
    else
      :ignored
    end
  end

  defp link_customer(%User{stripe_customer_id: customer} = user, customer), do: {:ok, user}
  defp link_customer(user, nil), do: {:ok, user}

  defp link_customer(user, customer) do
    user
    |> Ecto.Changeset.change(stripe_customer_id: customer)
    |> Ecto.Changeset.unique_constraint(:stripe_customer_id)
    |> Repo.update()
  end

  defp user_by_reference(id) when is_binary(id) do
    case Integer.parse(id) do
      {id, ""} -> Repo.get(User, id)
      _ -> nil
    end
  end

  defp user_by_reference(id) when is_integer(id), do: Repo.get(User, id)
  defp user_by_reference(_), do: nil

  # Newer API versions moved the period from the subscription to its items.
  defp period_end(subscription) do
    unix =
      subscription["current_period_end"] ||
        get_in(subscription, ["items", "data", Access.at(0), "current_period_end"])

    if is_integer(unix), do: DateTime.from_unix!(unix)
  end

  defp config(key), do: Application.get_env(:rnews, __MODULE__, [])[key]
end
