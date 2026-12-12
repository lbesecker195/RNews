defmodule RNewsWeb.BillingLiveTest do
  use RNewsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest
  import RNews.AccountsFixtures
  import RNews.SitesFixtures
  import RNews.StripeHelpers

  alias RNews.Accounts.User

  test "requires login", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, ~p"/billing")
  end

  describe "signed in" do
    setup :register_and_log_in_user

    test "an account without a subscription sees the plan and subscribes through Checkout",
         %{conn: conn, scope: scope} do
      scope |> site_fixture() |> category_fixture(%{interval_hours: 6})
      stub_stripe()

      {:ok, lv, _html} = live(conn, ~p"/billing")
      assert lv |> element("#billing-status") |> render() =~ "Not subscribed"
      assert lv |> element("#billing-price") |> render() =~ "$29 a month"
      assert lv |> element("#billing-usage") |> render() =~ "4 of 10"
      assert lv |> element("#billing-plan") |> render() =~ "English, plus up to 2 more languages"

      assert has_element?(
               lv,
               ~s(#billing-enterprise a[href^="mailto:enterprise@example.com"])
             )

      # Its details are agreed with each customer.
      refute lv |> element("#billing-enterprise p") |> render() =~
               ~r/\d+ (articles|languages|words)/

      assert {:error, {:redirect, %{to: "https://stripe.test/v1/checkout/sessions"}}} =
               lv |> element("#billing-subscribe") |> render_click()

      assert_received {:stripe_post, "/v1/checkout/sessions", %{"success_url" => success}}
      assert success =~ "/billing?checkout=success"
    end

    test "updates itself when Stripe's webhook activates the subscription",
         %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/billing?checkout=success")
      assert render(lv) =~ "starts as soon as Stripe confirms"

      user = subscribe_user(scope.user)
      send(lv.pid, {:billing_updated, user})

      assert lv |> element("#billing-status") |> render() =~ "Active"
      assert has_element?(lv, "#billing-manage")
      refute has_element?(lv, "#billing-subscribe")
    end

    test "a subscriber manages billing in Stripe's portal", %{conn: conn, scope: scope} do
      subscribe_user(scope)
      stub_stripe()

      {:ok, lv, _html} = live(conn, ~p"/billing")

      assert {:error, {:redirect, %{to: "https://stripe.test/v1/billing_portal/sessions"}}} =
               lv |> element("#billing-manage") |> render_click()
    end

    test "an Enterprise account sees what it uses, and no standard price or limit",
         %{conn: conn, scope: scope} do
      scope |> subscribe_user() |> enterprise_user()

      {:ok, lv, _html} = live(conn, ~p"/billing")
      assert lv |> element("#billing-plan-name") |> render() =~ "Enterprise"
      refute lv |> element("#billing-plan") |> render() =~ ~r/of 100|1,000/
      refute has_element?(lv, "#billing-usage progress")
      assert has_element?(lv, ~s(#billing-agreed a[href^="mailto:enterprise@example.com"]))
      refute has_element?(lv, "#billing-price")
      refute has_element?(lv, "#billing-enterprise")
    end

    test "an exempt account needs no subscription", %{conn: conn, scope: scope} do
      RNews.Repo.update!(Ecto.Changeset.change(scope.user, billing_exempt: true))

      {:ok, lv, _html} = live(conn, ~p"/billing")
      assert lv |> element("#billing-status") |> render() =~ "Included"
      refute has_element?(lv, "#billing-subscribe")
      assert lv |> element("#billing-usage") |> render() =~ "no limit"
      assert %User{billing_exempt: true} = RNews.Repo.get!(User, scope.user.id)
    end
  end
end
