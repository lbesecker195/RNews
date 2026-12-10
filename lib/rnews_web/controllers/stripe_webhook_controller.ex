defmodule RNewsWeb.StripeWebhookController do
  @moduledoc """
  Receives Stripe's subscription events. Configure the endpoint in Stripe as
  `https://<PHX_HOST>/webhooks/stripe` with `checkout.session.completed` and
  `customer.subscription.created`, `.updated` and `.deleted`.
  """
  use RNewsWeb, :controller

  require Logger

  alias RNews.Billing

  def create(conn, _params) do
    raw = conn.assigns[:raw_body] || ""

    with :ok <-
           Billing.Stripe.verify_webhook(
             raw,
             conn |> get_req_header("stripe-signature") |> List.first()
           ),
         {:ok, event} <- Jason.decode(raw) do
      case Billing.handle_event(event) do
        {:error, reason} ->
          Logger.error(
            "Stripe event #{event["id"]} (#{event["type"]}) failed: #{inspect(reason)}"
          )

          send_resp(conn, 500, "")

        _ ->
          send_resp(conn, 200, "")
      end
    else
      {:error, reason} ->
        Logger.warning("Rejected a Stripe webhook: #{inspect(reason)}")
        send_resp(conn, 400, "")
    end
  end
end
