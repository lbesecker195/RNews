defmodule RNews.BillingTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures
  import RNews.SitesFixtures
  import RNews.StripeHelpers

  alias RNews.Accounts.User
  alias RNews.Billing
  alias RNews.Billing.Stripe

  setup do
    scope = user_scope_fixture()
    %{scope: scope, user: scope.user}
  end

  describe "publishing?/1" do
    test "active, trialing and past_due publish; nothing else does unless exempt" do
      for status <- ~w(active trialing past_due),
          do: assert(Billing.publishing?(%User{subscription_status: status}))

      for status <- [nil, "canceled", "unpaid", "incomplete", "incomplete_expired", "paused"],
          do: refute(Billing.publishing?(%User{subscription_status: status}))

      assert Billing.publishing?(%User{billing_exempt: true})
    end
  end

  describe "the plan's articles a day" do
    test "a section that would pass the limit is refused", %{scope: scope} do
      site = site_fixture(scope)
      # 4 + 4 a day; the plan includes 10.
      category_fixture(site, %{name: "One", interval_hours: 6})
      other = category_fixture(site, %{name: "Two", interval_hours: 6})

      assert {:error, changeset} =
               RNews.Sites.create_category(site, %{
                 name: "Three",
                 keywords_text: "x",
                 interval_hours: 6
               })

      assert "would make 12 articles a day across your sections, and your plan includes 10. Write less often or pause another section" in errors_on(
               changeset
             ).interval_hours

      # Daily is fine, and so is a paused section at any frequency.
      assert {:ok, _} =
               RNews.Sites.create_category(site, %{
                 name: "Daily",
                 keywords_text: "x",
                 interval_hours: 24
               })

      assert {:ok, _} =
               RNews.Sites.create_category(site, %{
                 name: "Off",
                 keywords_text: "x",
                 interval_hours: 1,
                 enabled: false
               })

      # Turning the second section hourly is refused; renaming it is not.
      assert {:error, _} = RNews.Sites.update_category(other, %{interval_hours: 1})
      assert {:ok, _} = RNews.Sites.update_category(other, %{name: "Renamed"})
    end

    test "Enterprise allows more articles a day", %{scope: scope} do
      site = scope |> enterprise_user() |> site_fixture()
      # 24 each; the plan includes 100.
      for n <- 1..4, do: category_fixture(site, %{name: "Hourly #{n}", interval_hours: 1})

      assert {:error, changeset} =
               RNews.Sites.create_category(site, %{
                 name: "Fifth",
                 keywords_text: "x",
                 interval_hours: 1
               })

      assert [message] = errors_on(changeset).interval_hours
      assert message =~ "your plan includes 100"
    end

    test "exempt accounts have no limit", %{scope: scope, user: user} do
      Repo.update!(Ecto.Changeset.change(user, billing_exempt: true))
      site = site_fixture(scope)
      for n <- 1..3, do: category_fixture(site, %{name: "Hourly #{n}", interval_hours: 1})
      assert Billing.scheduled_per_day(user.id) == 72
    end
  end

  describe "the plan's article length" do
    test "is 500 words, and up to 1,000 on Enterprise", %{scope: scope} do
      site = site_fixture(scope)
      section = category_fixture(site)
      assert section.article_words == 500

      assert {:error, changeset} = RNews.Sites.update_category(section, %{article_words: 1_000})

      assert "can be up to 500 on your plan. Longer articles need Enterprise" in errors_on(
               changeset
             ).article_words

      enterprise_user(scope)

      assert {:ok, %{article_words: 1_000}} =
               RNews.Sites.update_category(section, %{article_words: 1_000})

      assert {:error, _} = RNews.Sites.update_category(section, %{article_words: 5_000})
    end
  end

  describe "manual_run/3" do
    test "needs a subscription, then waits out the section's interval", %{
      scope: scope,
      user: user
    } do
      category = scope |> site_fixture() |> category_fixture(%{interval_hours: 6})
      now = DateTime.utc_now(:second)

      assert {:error, :not_subscribed} = Billing.manual_run(user, category, now)

      subscribe_user(user)
      assert :ok = Billing.manual_run(user, category, now)

      ran = %{category | last_run_at: DateTime.add(now, -1, :hour)}
      assert {:error, {:too_soon, ready_at}} = Billing.manual_run(user, ran, now)
      assert ready_at == DateTime.add(now, 5, :hour)
      assert :ok = Billing.manual_run(user, ran, DateTime.add(now, 5, :hour))
    end

    test "exempt accounts can run a section any time", %{scope: scope, user: user} do
      Repo.update!(Ecto.Changeset.change(user, billing_exempt: true))
      category = scope |> site_fixture() |> category_fixture()
      assert :ok = Billing.manual_run(user, %{category | last_run_at: DateTime.utc_now(:second)})
    end
  end

  describe "verify_webhook/2" do
    test "accepts Stripe's signature over the raw body" do
      body = ~s({"id":"evt_1"})
      assert :ok = Stripe.verify_webhook(body, stripe_signature(body))
      # Stripe sends two v1 signatures while a secret is rolled.
      assert :ok = Stripe.verify_webhook(body, "v1=deadbeef," <> stripe_signature(body))
    end

    test "rejects a wrong body, a wrong secret, an old timestamp or no header" do
      body = ~s({"id":"evt_1"})

      assert {:error, :invalid_signature} =
               Stripe.verify_webhook(body <> " ", stripe_signature(body))

      assert {:error, :invalid_signature} =
               Stripe.verify_webhook(
                 body,
                 stripe_signature(body, System.system_time(:second), "whsec_other")
               )

      old = System.system_time(:second) - 301

      assert {:error, :timestamp_out_of_tolerance} =
               Stripe.verify_webhook(body, stripe_signature(body, old))

      assert {:error, :missing_signature} = Stripe.verify_webhook(body, nil)
      assert {:error, :malformed_signature} = Stripe.verify_webhook(body, "nonsense")
    end
  end

  describe "handle_event/1" do
    test "a completed checkout links the customer and reads the subscription from Stripe",
         %{user: user} do
      stub_stripe(%{"sub_new" => subscription("sub_new", "cus_new", "active")})
      Billing.subscribe(user)

      event = %{
        "type" => "checkout.session.completed",
        "data" => %{
          "object" => %{
            "mode" => "subscription",
            "metadata" => %{"app" => "rnews"},
            "client_reference_id" => to_string(user.id),
            "customer" => "cus_new",
            "subscription" => "sub_new"
          }
        }
      }

      assert {:ok, updated} = Billing.handle_event(event)

      assert %{
               stripe_customer_id: "cus_new",
               subscription_id: "sub_new",
               subscription_status: "active"
             } = updated

      assert updated.current_period_end == DateTime.from_unix!(1_798_675_200)
      assert Billing.publishing?(updated)
      assert_received {:billing_updated, %User{subscription_status: "active"}}
    end

    test "subscription events find the account by customer, or by metadata the first time",
         %{user: user} do
      stub_stripe(%{
        "sub_1" =>
          subscription("sub_1", "cus_1", "trialing", %{
            "metadata" => %{"app" => "rnews", "user_id" => to_string(user.id)}
          })
      })

      event = %{
        "type" => "customer.subscription.created",
        "data" => %{"object" => %{"id" => "sub_1", "metadata" => %{"app" => "rnews"}}}
      }

      assert {:ok, %{stripe_customer_id: "cus_1", subscription_status: "trialing"}} =
               Billing.handle_event(event)
    end

    test "the event body is not trusted: the status comes from Stripe", %{user: user} do
      user = subscribe_user(user)

      stub_stripe(%{
        "sub_#{user.id}" => subscription("sub_#{user.id}", "cus_#{user.id}", "canceled")
      })

      # A forged or stale body claiming "active" still ends up canceled.
      event = %{
        "type" => "customer.subscription.updated",
        "data" => %{
          "object" => %{
            "id" => "sub_#{user.id}",
            "status" => "active",
            "metadata" => %{"app" => "rnews"}
          }
        }
      }

      assert {:ok, %{subscription_status: "canceled"} = updated} = Billing.handle_event(event)
      refute Billing.publishing?(updated)
    end

    test "an old subscription's cancellation does not end a newer one", %{user: user} do
      user = subscribe_user(user)
      stub_stripe(%{"sub_old" => subscription("sub_old", "cus_#{user.id}", "canceled")})

      event = %{
        "type" => "customer.subscription.deleted",
        "data" => %{"object" => %{"id" => "sub_old", "metadata" => %{"app" => "rnews"}}}
      }

      assert :ignored = Billing.handle_event(event)
      assert Repo.get!(User, user.id).subscription_status == "active"
    end

    test "a subscription tagged enterprise puts the account on that plan", %{user: user} do
      user = subscribe_user(user)

      assert {:ok, %{plan: "enterprise"}} = send_subscription(user, "active", "enterprise")

      assert Billing.limits(Repo.get!(User, user.id)).translations ==
               length(RNews.Locales.translations())
    end

    test "a standard subscription that still runs does not end a live Enterprise one",
         %{user: user} do
      user = user |> subscribe_user() |> enterprise_user()
      stub_stripe(%{"sub_old" => subscription("sub_old", "cus_#{user.id}", "active")})

      event = %{
        "type" => "customer.subscription.updated",
        "data" => %{"object" => %{"id" => "sub_old", "metadata" => %{"app" => "rnews"}}}
      }

      assert :ignored = Billing.handle_event(event)
      assert Repo.get!(User, user.id).plan == "enterprise"
    end

    test "leaving Enterprise brings sites and sections back within the standard plan",
         %{scope: scope} do
      scope = scope |> subscribe_user() |> enterprise_user()
      site = site_fixture(scope, %{translation_locales: ["es", "fr", "ja"]})
      # 8 + 24 + 1 a day; the standard plan includes 10.
      first = category_fixture(site, %{name: "One", interval_hours: 3, article_words: 1_000})
      hourly = category_fixture(site, %{name: "Two", interval_hours: 1})
      daily = category_fixture(site, %{name: "Three", interval_hours: 24})

      # A canceled Enterprise subscription only stops publishing.
      assert {:ok, %{plan: "enterprise"}} =
               send_subscription(scope.user, "canceled", "enterprise")

      assert reload(site).translation_locales == ["es", "fr", "ja"]

      assert {:ok, %{plan: "standard"}} = send_subscription(scope.user, "active", nil)
      assert reload(site).translation_locales == ["es", "fr"]
      assert %{article_words: 500, enabled: true} = reload(first)
      refute reload(hourly).enabled
      assert reload(daily).enabled
    end

    test "Stripe being unreachable is an error, so the webhook is retried" do
      stub_stripe(%{})

      event = %{
        "type" => "customer.subscription.updated",
        "data" => %{"object" => %{"id" => "sub_gone", "metadata" => %{"app" => "rnews"}}}
      }

      assert {:error, "Stripe returned 404: No such subscription: 'sub_gone'"} =
               Billing.handle_event(event)
    end

    test "another app's checkout is ignored, even when its reference is an RNews user id",
         %{user: user} do
      # CSuiteFinder shares the Stripe account; its sessions carry no RNews tag.
      event = %{
        "type" => "checkout.session.completed",
        "data" => %{
          "object" => %{
            "mode" => "subscription",
            "metadata" => %{"kind" => "seat"},
            "client_reference_id" => to_string(user.id),
            "customer" => "cus_csuite",
            "subscription" => "sub_csuite"
          }
        }
      }

      assert :ignored = Billing.handle_event(event)
      assert %User{stripe_customer_id: nil, subscription_status: nil} = Repo.get!(User, user.id)
    end

    test "another app's subscription events are ignored without asking Stripe", %{user: user} do
      # No stub: a call to Stripe would fail the test.
      event = %{
        "type" => "customer.subscription.updated",
        "data" => %{
          "object" => %{
            "id" => "sub_csuite",
            "metadata" => %{"kind" => "seat", "user_id" => to_string(user.id)},
            "items" => %{"data" => [%{"price" => %{"id" => "price_csuite_seat"}}]}
          }
        }
      }

      assert :ignored = Billing.handle_event(event)
      assert Repo.get!(User, user.id).subscription_status == nil
    end

    test "a subscription on RNews's price counts as RNews's without the tag" do
      assert Billing.ours?(%{
               "items" => %{"data" => [%{"price" => %{"id" => "price_rnews_test"}}]}
             })

      refute Billing.ours?(%{
               "metadata" => %{},
               "items" => %{"data" => [%{"price" => %{"id" => "price_x"}}]}
             })
    end

    test "other events are ignored" do
      assert :ignored =
               Billing.handle_event(%{"type" => "invoice.paid", "data" => %{"object" => %{}}})
    end
  end

  # Stripe's event for the user's own subscription, in `status` and on `plan`.
  defp send_subscription(user, status, plan) do
    id = "sub_#{user.id}"
    metadata = if plan, do: %{"app" => "rnews", "plan" => plan}, else: %{"app" => "rnews"}

    stub_stripe(%{id => subscription(id, "cus_#{user.id}", status, %{"metadata" => metadata})})

    Billing.handle_event(%{
      "type" => "customer.subscription.updated",
      "data" => %{"object" => %{"id" => id, "metadata" => metadata}}
    })
  end

  describe "subscribe_url/2" do
    test "sends a new subscriber to Checkout with the plan's price", %{user: user} do
      stub_stripe()

      assert {:ok, "https://stripe.test/v1/checkout/sessions"} =
               Billing.subscribe_url(user, "https://app.test/billing")

      assert_received {:stripe_post, "/v1/checkout/sessions", form}
      assert form["mode"] == "subscription"
      assert form["line_items[0][price]"] == "price_rnews_test"
      assert form["line_items[0][quantity]"] == "1"
      assert form["client_reference_id"] == to_string(user.id)
      assert form["subscription_data[metadata][user_id]"] == to_string(user.id)
      assert form["metadata[app]"] == "rnews"
      assert form["subscription_data[metadata][app]"] == "rnews"
      assert form["customer_email"] == user.email
      assert form["success_url"] == "https://app.test/billing?checkout=success"
      assert form["cancel_url"] == "https://app.test/billing"
    end

    test "sends a subscriber to the portal instead of a second subscription", %{user: user} do
      subscribe_user(user)
      stub_stripe()

      assert {:ok, "https://stripe.test/v1/billing_portal/sessions"} =
               Billing.subscribe_url(user, "https://app.test/billing")

      assert_received {:stripe_post, "/v1/billing_portal/sessions", %{"customer" => "cus_" <> _}}
    end
  end
end
