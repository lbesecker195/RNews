defmodule RNews.StripeHelpers do
  @moduledoc "Signed Stripe webhooks and a stubbed Stripe API for tests."

  @secret "whsec_rnews_test"

  def stripe_signature(body, timestamp \\ System.system_time(:second), secret \\ @secret) do
    signature =
      :hmac
      |> :crypto.mac(:sha256, secret, "#{timestamp}.#{body}")
      |> Base.encode16(case: :lower)

    "t=#{timestamp},v1=#{signature}"
  end

  @doc """
  Stubs the Stripe API. `subscriptions` maps a subscription id to the object
  GET /v1/subscriptions/:id returns; POSTs are sent to the test process as
  `{:stripe_post, path, form}` and answered with a URL.
  """
  def stub_stripe(subscriptions \\ %{}) do
    test_pid = self()

    Req.Test.stub(RNews.Billing.Stripe, fn conn ->
      case {conn.method, conn.request_path} do
        {"GET", "/v1/subscriptions/" <> id} ->
          case Map.fetch(subscriptions, id) do
            {:ok, subscription} ->
              Req.Test.json(conn, subscription)

            :error ->
              conn
              |> Plug.Conn.put_status(404)
              |> Req.Test.json(%{"error" => %{"message" => "No such subscription: '#{id}'"}})
          end

        {"POST", path} ->
          {:ok, body, conn} = Plug.Conn.read_body(conn)
          send(test_pid, {:stripe_post, path, URI.decode_query(body)})
          Req.Test.json(conn, %{"url" => "https://stripe.test#{path}"})
      end
    end)
  end

  def subscription(id, customer, status, attrs \\ %{}) do
    Map.merge(
      %{
        "id" => id,
        "object" => "subscription",
        "customer" => customer,
        "status" => status,
        "metadata" => %{"app" => "rnews"},
        "items" => %{
          "data" => [
            %{"price" => %{"id" => "price_rnews_test"}, "current_period_end" => 1_798_675_200}
          ]
        }
      },
      attrs
    )
  end
end
