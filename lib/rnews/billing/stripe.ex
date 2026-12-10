defmodule RNews.Billing.Stripe do
  @moduledoc """
  The few Stripe calls RNews needs, over raw HTTP with Req: a hosted Checkout
  Session to subscribe, a customer portal session to manage the subscription,
  a subscription lookup, and webhook signature checks.

  Stripe hosts every page that sees a card, so no card data and no publishable
  key ever reach this app. Tests swap the HTTP layer with
  `req_options: [plug: {Req.Test, RNews.Billing.Stripe}]`.
  """

  @api "https://api.stripe.com/v1"
  # RNews shares its Stripe account with other apps, and Stripe sends every
  # webhook endpoint every event in the account. This tag on RNews's checkout
  # sessions and subscriptions is how each app tells its own apart.
  @app_tag "rnews"
  # Stripe's own tolerance for replayed webhooks.
  @tolerance_seconds 300

  def configured?, do: is_binary(config(:secret_key)) and is_binary(config(:price_id))

  def app_tag, do: @app_tag
  def price_id, do: config(:price_id)

  @doc """
  A Checkout Session for the monthly plan. `client_reference_id` and the
  subscription's metadata carry the user id back on the webhook, so a payment
  finds its account without trusting anything typed on Stripe's page.
  """
  def create_checkout_session(user, success_url, cancel_url) do
    customer =
      if user.stripe_customer_id,
        do: [customer: user.stripe_customer_id],
        else: [customer_email: user.email]

    trial =
      case config(:trial_days) do
        days when is_integer(days) and days > 0 -> ["subscription_data[trial_period_days]": days]
        _ -> []
      end

    fields =
      [
        mode: "subscription",
        "line_items[0][price]": config(:price_id),
        "line_items[0][quantity]": 1,
        client_reference_id: user.id,
        "metadata[app]": @app_tag,
        "metadata[user_id]": user.id,
        "subscription_data[metadata][app]": @app_tag,
        "subscription_data[metadata][user_id]": user.id,
        allow_promotion_codes: true,
        success_url: success_url,
        cancel_url: cancel_url
      ] ++ customer ++ trial

    with {:ok, %{"url" => url}} <- post("/checkout/sessions", fields), do: {:ok, url}
  end

  @doc "A customer portal session: Stripe's page to change card, see invoices or cancel."
  def create_portal_session(%{stripe_customer_id: customer}, return_url)
      when is_binary(customer) do
    fields =
      [customer: customer, return_url: return_url] ++
        if(id = config(:portal_configuration), do: [configuration: id], else: [])

    with {:ok, %{"url" => url}} <- post("/billing_portal/sessions", fields), do: {:ok, url}
  end

  def create_portal_session(_user, _return_url), do: {:error, "no Stripe customer yet"}

  def get_subscription(id), do: get("/subscriptions/#{URI.encode(id)}")

  @doc """
  Checks that a webhook came from Stripe. The signature covers the raw request
  body (see `RNewsWeb.CacheBodyReader`) and a timestamp, so a captured request
  cannot be replayed later.
  """
  def verify_webhook(_raw_body, nil), do: {:error, :missing_signature}

  def verify_webhook(raw_body, header) when is_binary(raw_body) and is_binary(header) do
    with secret when is_binary(secret) <- config(:webhook_secret),
         {:ok, timestamp, signatures} <- parse_signature(header),
         :ok <- check_age(timestamp) do
      expected =
        :hmac
        |> :crypto.mac(:sha256, secret, "#{timestamp}.#{raw_body}")
        |> Base.encode16(case: :lower)

      # Stripe sends more than one v1 signature while a secret is being rolled.
      if Enum.any?(signatures, &Plug.Crypto.secure_compare(&1, expected)),
        do: :ok,
        else: {:error, :invalid_signature}
    else
      nil -> {:error, :not_configured}
      {:error, reason} -> {:error, reason}
    end
  end

  defp parse_signature(header) do
    parts = header |> String.split(",") |> Enum.map(&String.split(String.trim(&1), "=", parts: 2))

    timestamp =
      Enum.find_value(parts, fn
        ["t", v] -> v
        _ -> nil
      end)

    signatures = for ["v1", v] <- parts, do: v

    if timestamp && signatures != [],
      do: {:ok, timestamp, signatures},
      else: {:error, :malformed_signature}
  end

  defp check_age(timestamp) do
    with {seconds, ""} <- Integer.parse(timestamp),
         age when age <= @tolerance_seconds <- abs(System.system_time(:second) - seconds) do
      :ok
    else
      _ -> {:error, :timestamp_out_of_tolerance}
    end
  end

  defp post(path, fields), do: request(method: :post, url: @api <> path, form: fields)
  defp get(path), do: request(method: :get, url: @api <> path)

  defp request(opts) do
    opts
    |> Keyword.merge(auth: {:basic, "#{config(:secret_key)}:"}, receive_timeout: 30_000)
    |> Keyword.merge(config(:req_options) || [])
    |> Req.request()
    |> case do
      {:ok, %Req.Response{status: status, body: body}} when status in 200..299 ->
        {:ok, body}

      {:ok, %Req.Response{status: status, body: %{"error" => %{"message" => message}}}} ->
        {:error, "Stripe returned #{status}: #{message}"}

      {:ok, %Req.Response{status: status}} ->
        {:error, "Stripe returned #{status}"}

      {:error, exception} ->
        {:error, "could not reach Stripe: #{Exception.message(exception)}"}
    end
  end

  defp config(key), do: Application.get_env(:rnews, RNews.Billing, [])[key]
end
