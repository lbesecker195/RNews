defmodule RNewsWeb.StripeWebhookControllerTest do
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures
  import RNews.StripeHelpers

  alias RNews.Accounts.User

  defp deliver(conn, body, signature) do
    conn
    |> put_req_header("content-type", "application/json")
    |> put_req_header("stripe-signature", signature)
    |> post("/webhooks/stripe", body)
  end

  test "a signed event updates the account", %{conn: conn} do
    user = user_fixture()
    stub_stripe(%{"sub_9" => subscription("sub_9", "cus_9", "active")})

    body =
      Jason.encode!(%{
        "id" => "evt_1",
        "type" => "checkout.session.completed",
        "data" => %{
          "object" => %{
            "mode" => "subscription",
            "metadata" => %{"app" => "rnews"},
            "client_reference_id" => to_string(user.id),
            "customer" => "cus_9",
            "subscription" => "sub_9"
          }
        }
      })

    assert deliver(conn, body, stripe_signature(body)).status == 200

    assert %User{subscription_status: "active", stripe_customer_id: "cus_9"} =
             RNews.Repo.get!(User, user.id)
  end

  test "an unsigned or tampered event is refused", %{conn: conn} do
    body =
      ~s({"id":"evt_2","type":"customer.subscription.updated","data":{"object":{"id":"sub_x"}}})

    assert deliver(conn, body, stripe_signature(body <> "x")).status == 400

    assert build_conn()
           |> put_req_header("content-type", "application/json")
           |> post("/webhooks/stripe", body)
           |> Map.fetch!(:status) == 400
  end

  test "answers 500 when Stripe cannot be read, so Stripe retries", %{conn: conn} do
    stub_stripe(%{})

    body =
      ~s({"id":"evt_3","type":"customer.subscription.updated","data":{"object":{"id":"sub_missing","metadata":{"app":"rnews"}}}})

    assert deliver(conn, body, stripe_signature(body)).status == 500
  end
end
