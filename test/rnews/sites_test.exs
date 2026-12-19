defmodule RNews.SitesTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures

  alias RNews.Sites
  alias RNews.Sites.{Category, Site}
  alias RNews.Workers.TranslateCategory

  setup do
    %{scope: user_scope_fixture()}
  end

  describe "create_site/2" do
    test "derives the subdomain from the name and publishes in English only", %{scope: scope} do
      {:ok, site} = Sites.create_site(scope, %{name: "Tech Wire Daily"})
      assert site.slug == "tech-wire-daily"
      assert site.translation_locales == []
      assert Sites.locales(site) == ["en"]
    end

    test "the standard plan has two languages besides English", %{scope: scope} do
      assert {:ok, site} =
               Sites.create_site(scope, %{name: "Two", translation_locales: ["es", "ja"]})

      assert Sites.locales(site) == ["en", "es", "ja"]

      too_many = ["es", "ja", "fr"]
      message = "pick up to 2 on your plan. More languages need Enterprise"

      assert {:error, cs} =
               Sites.create_site(scope, %{name: "Three", translation_locales: too_many})

      assert message in errors_on(cs).translation_locales

      assert {:error, cs} = Sites.update_site(scope, site, %{translation_locales: too_many})
      assert message in errors_on(cs).translation_locales
    end

    test "Enterprise has every language", %{scope: scope} do
      all = RNews.Locales.translations()

      assert {:ok, site} =
               scope
               |> enterprise_user()
               |> Sites.create_site(%{name: "All", translation_locales: all})

      assert Sites.locales(site) == ["en" | all]
    end

    test "rejects reserved and malformed subdomains", %{scope: scope} do
      assert {:error, cs} = Sites.create_site(scope, %{name: "x", slug: "www"})
      assert "is reserved" in errors_on(cs).slug

      assert {:error, cs} = Sites.create_site(scope, %{name: "x", slug: "bad_slug!"})
      assert errors_on(cs).slug != []
    end

    test "normalizes the custom domain and lets anyone claim it until verified",
         %{scope: scope} do
      {:ok, site} =
        Sites.create_site(scope, %{name: "A", custom_domain: " https://News.Example.com/path "})

      assert site.custom_domain == "news.example.com"
      assert is_nil(site.domain_verified_at)

      # An unverified claim must not block the real owner.
      assert {:ok, _} =
               Sites.create_site(user_scope_fixture(), %{
                 name: "B",
                 custom_domain: "news.example.com"
               })

      assert {:error, cs} = Sites.create_site(scope, %{name: "C", custom_domain: "not a domain"})
      assert errors_on(cs).custom_domain != []

      assert {:error, cs} =
               Sites.create_site(scope, %{name: "D", custom_domain: "evil.localhost"})

      assert "must be a domain you own" in errors_on(cs).custom_domain
    end

    test "parses header links", %{scope: scope} do
      {:ok, site} =
        Sites.create_site(scope, %{
          name: "A",
          header_links_text: "About | /about\nShop | https://shop.example.com"
        })

      assert [%{label: "About", url: "/about"}, %{label: "Shop", url: "https://shop.example.com"}] =
               site.header_links

      assert {:error, cs} =
               Sites.create_site(scope, %{
                 name: "B",
                 header_links_text: "Bad | javascript:alert(1)"
               })

      assert errors_on(cs).header_links_text != []
    end

    test "takes an AdSense publisher ID, a bare pub- ID or the whole snippet", %{scope: scope} do
      snippet = """
      <script async src="https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client=ca-pub-3179395830180221"
           crossorigin="anonymous"></script>
      """

      for {input, n} <-
            Enum.with_index([snippet, "ca-pub-3179395830180221", " pub-3179395830180221 "]) do
        {:ok, site} = Sites.create_site(scope, %{name: "Ads #{n}", adsense_client: input})
        assert site.adsense_client == "ca-pub-3179395830180221", input
      end

      {:ok, site} = Sites.create_site(scope, %{name: "No ads", adsense_client: ""})
      assert site.adsense_client == nil

      {:ok, site} =
        Sites.update_site(scope, %{site | adsense_client: nil}, %{
          adsense_client: "ca-pub-1234567890123456"
        })

      {:ok, site} = Sites.update_site(scope, site, %{adsense_client: ""})
      assert site.adsense_client == nil

      for bad <- ["ca-pub-12", "<script>alert(1)</script>", "pub-123abc"] do
        assert {:error, cs} = Sites.create_site(scope, %{name: "Bad", adsense_client: bad})
        assert errors_on(cs).adsense_client != [], bad
      end
    end
  end

  test "sites are only visible to their owner", %{scope: scope} do
    site = site_fixture(scope)
    other = user_scope_fixture()

    assert Sites.get_site!(scope, site.id).id == site.id
    assert_raise Ecto.NoResultsError, fn -> Sites.get_site!(other, site.id) end
    assert Sites.list_sites(other) == []
  end

  describe "site_for_host/1" do
    test "finds sites by subdomain and verified custom domain only", %{scope: scope} do
      site = site_fixture(scope, %{slug: "acme", custom_domain: "news.acme.com"})

      assert %Site{id: id} = Sites.site_for_host("acme.localhost")
      assert id == site.id
      assert Sites.site_for_host("news.acme.com") == nil

      site
      |> Ecto.Changeset.change(domain_verified_at: DateTime.utc_now(:second))
      |> Repo.update!()

      assert %Site{id: ^id} = Sites.site_for_host("NEWS.ACME.COM.")
      assert Sites.site_for_host("localhost") == nil
      assert Sites.site_for_host("127.0.0.1") == nil
      assert Sites.site_for_host("other.localhost") == nil
      assert Sites.site_for_host("a.acme.localhost") == nil
    end
  end

  test "analytics IDs are taken from a pasted tag", %{scope: scope} do
    {:ok, site} =
      Sites.create_site(scope, %{
        name: "Counted",
        ga4_id: ~s|<script async src="https://www.googletagmanager.com/gtag/js?id=G-test123456">|,
        ssa_id:
          ~s|<script src="https://seriouslysimpleanalytics.com/wa.js" data-site="acct_abc123">|
      })

    assert {site.ga4_id, site.ssa_id} == {"G-TEST123456", "acct_abc123"}

    {:ok, site} = Sites.update_site(scope, site, %{ga4_id: "", ssa_id: ""})
    assert {site.ga4_id, site.ssa_id} == {nil, nil}

    assert {:error, changeset} =
             Sites.create_site(scope, %{name: "Bad", ga4_id: "UA-12345", ssa_id: "abc"})

    assert [_] = errors_on(changeset).ga4_id
    assert [_] = errors_on(changeset).ssa_id
  end

  describe "categories" do
    test "parse keywords, schedule the first run and queue name translation", %{scope: scope} do
      site = site_fixture(scope)

      {:ok, category} =
        Sites.create_category(site, %{
          name: "EVs",
          keywords_text: "electric vehicles,  EV charging , ev charging,"
        })

      assert category.keywords == ["electric vehicles", "EV charging"]
      assert category.slug == "evs"
      assert category.next_run_at
      assert_enqueued(worker: TranslateCategory, args: %{category_id: category.id})

      assert_enqueued(
        worker: RNews.Workers.WriteHeadlineKeywords,
        args: %{category_id: category.id}
      )
    end

    test "may be named like a language code", %{scope: scope} do
      site = site_fixture(scope)

      assert {:ok, %{slug: "it"}} =
               Sites.create_category(site, %{name: "IT", keywords_text: "cloud computing"})
    end

    test "require keywords and known windows", %{scope: scope} do
      site = site_fixture(scope)

      assert {:error, cs} = Sites.create_category(site, %{name: "Empty", keywords_text: " , "})
      assert errors_on(cs).keywords_text != []

      assert {:error, cs} =
               Sites.create_category(site, %{name: "X", keywords_text: "x", lookback_hours: 5})

      assert errors_on(cs).lookback_hours != []
    end

    test "keep an optional description of what the section covers", %{scope: scope} do
      site = site_fixture(scope)

      {:ok, category} =
        Sites.create_category(site, %{
          name: "CEOs",
          keywords_text: "CEO",
          description: "  Vision, M&A, market shifts, and board-level strategy. "
        })

      assert category.description == "Vision, M&A, market shifts, and board-level strategy."

      {:ok, category} = Sites.update_category(category, %{description: "  "})
      assert category.description == nil

      assert {:error, cs} =
               Sites.update_category(category, %{description: String.duplicate("x", 301)})

      assert errors_on(cs).description != []
    end

    test "slugs are unique per site", %{scope: scope} do
      site = site_fixture(scope)
      category_fixture(site, %{name: "Politics"})
      assert {:error, cs} = Sites.create_category(site, %{name: "Politics", keywords_text: "x"})
      assert errors_on(cs).slug != []

      assert {:ok, _} =
               Sites.create_category(site_fixture(scope), %{name: "Politics", keywords_text: "x"})
    end

    test "localized names fall back to English" do
      category = %Category{name: "Politics", name_translations: %{"es" => "Política"}}
      assert Category.localized_name(category, "es") == "Política"
      assert Category.localized_name(category, "ja") == "Politics"
    end
  end

  test "claim_due_categories/1 claims due, enabled categories once", %{scope: scope} do
    subscribe_user(scope)
    site = site_fixture(scope)
    due = category_fixture(site, %{name: "Due", interval_hours: 6})
    paused = category_fixture(site, %{name: "Paused", enabled: false})
    now = DateTime.add(DateTime.utc_now(:second), 60)

    assert {:ok, [claimed]} = Sites.claim_due_categories(now)
    assert claimed.id == due.id
    assert reload(due).next_run_at == DateTime.add(now, 6, :hour)
    assert {:ok, []} = Sites.claim_due_categories(now)
    assert reload(paused).next_run_at
  end

  describe "next_run_at/2" do
    setup %{scope: scope} do
      site =
        scope
        |> site_fixture()
        |> Ecto.Changeset.change(daily_start: ~T[03:30:00], time_zone: "America/Los_Angeles")
        |> Repo.update!()

      %{site: site, daily: category_fixture(site, %{name: "Daily", interval_hours: 24})}
    end

    test "is the site's daily start, however long the last run took", %{daily: daily} do
      # Half past three in the morning there is 11:30 UTC in winter.
      for now <- [~U[2026-12-20 11:30:00Z], ~U[2026-12-20 11:52:41Z], ~U[2026-12-20 20:34:53Z]] do
        assert Sites.next_run_at(daily, now) == ~U[2026-12-21 11:30:00Z]
      end
    end

    test "follows the clocks of the site's time zone", %{daily: daily} do
      assert Sites.next_run_at(daily, ~U[2027-03-13 11:30:00Z]) == ~U[2027-03-14 10:30:00Z]
      assert Sites.next_run_at(daily, ~U[2027-11-06 10:30:00Z]) == ~U[2027-11-07 11:30:00Z]
    end

    test "is the same morning after a manual run, unless that is within the hour", %{daily: daily} do
      assert Sites.next_run_at(daily, ~U[2026-12-20 07:00:00Z]) == ~U[2026-12-20 11:30:00Z]
      assert Sites.next_run_at(daily, ~U[2026-12-20 11:00:00Z]) == ~U[2026-12-21 11:30:00Z]
    end

    test "keeps the days between for sections that publish less often", %{site: site} do
      other = category_fixture(site, %{name: "Other", interval_hours: 48})
      assert Sites.next_run_at(other, ~U[2026-12-20 11:40:00Z]) == ~U[2026-12-22 11:30:00Z]
      weekly = category_fixture(site, %{name: "Weekly", interval_hours: 168})
      assert Sites.next_run_at(weekly, ~U[2026-12-20 11:40:00Z]) == ~U[2026-12-27 11:30:00Z]
    end

    test "is the interval for sections that publish more often, and without a daily start",
         %{scope: scope, site: site} do
      now = ~U[2026-12-20 11:40:00Z]
      often = category_fixture(site, %{name: "Often", interval_hours: 6})
      assert Sites.next_run_at(often, now) == ~U[2026-12-20 17:40:00Z]

      other_site = category_fixture(site_fixture(scope), %{interval_hours: 24})
      assert Sites.next_run_at(other_site, now) == ~U[2026-12-21 11:40:00Z]
    end

    test "sets the next run when a section is claimed and when its article is done",
         %{scope: scope, daily: daily} do
      subscribe_user(scope)
      now = DateTime.add(DateTime.utc_now(:second), 60)
      assert {:ok, [claimed]} = Sites.claim_due_categories(now)
      assert claimed.id == daily.id
      assert reload(daily).next_run_at == Sites.next_run_at(daily, now)

      assert {:ok, done} = Sites.record_run(daily, :ok)
      assert done.next_run_at == Sites.next_run_at(daily, done.last_run_at)
    end
  end

  test "claim_due_categories/1 only claims sections of accounts that may publish" do
    now = DateTime.add(DateTime.utc_now(:second), 60)
    section = fn scope -> scope |> site_fixture() |> category_fixture() end

    unpaid = section.(user_scope_fixture())
    canceled = section.(subscribe_user(user_scope_fixture(), "canceled"))
    past_due = section.(subscribe_user(user_scope_fixture(), "past_due"))

    exempt_scope = user_scope_fixture()
    Repo.update!(Ecto.Changeset.change(exempt_scope.user, billing_exempt: true))
    exempt = section.(exempt_scope)

    assert {:ok, claimed} = Sites.claim_due_categories(now)
    assert claimed |> Enum.map(& &1.id) |> Enum.sort() == Enum.sort([past_due.id, exempt.id])

    # The others stay due, so they run on the first tick after subscribing.
    assert DateTime.compare(reload(unpaid).next_run_at, now) != :gt
    assert DateTime.compare(reload(canceled).next_run_at, now) != :gt
  end

  describe "list_public_categories/1" do
    test "leaves out sections that are switched off and have no articles", %{scope: scope} do
      site = site_fixture(scope)
      on = category_fixture(site, %{name: "On"})
      off = category_fixture(site, %{name: "Off", enabled: false})
      archive = category_fixture(site, %{name: "Archive", enabled: false})
      article_fixture(archive)

      assert Enum.map(Sites.list_public_categories(site), & &1.id) == [on.id, archive.id]
      assert Sites.get_public_category(site, off.slug) == nil
      assert Sites.get_public_category(site, archive.slug).id == archive.id
    end
  end

  describe "verify_domain/2" do
    test "accepts a CNAME to the site's own subdomain", %{scope: scope} do
      site =
        scope
        |> site_fixture(%{slug: "acme", custom_domain: "news.acme.com"})
        |> Ecto.Changeset.change(indexnow_at: DateTime.utc_now(:second))
        |> RNews.Repo.update!()

      assert Sites.cname_target(site) == "acme.localhost"

      RNews.FakeDNS.put(%{{"news.acme.com", :cname} => ["Acme.Localhost."]})
      assert {:ok, verified} = Sites.verify_domain(scope, site)
      assert verified.domain_verified_at
      assert Sites.site_for_host("news.acme.com").id == site.id

      # Its pages have new addresses, so search engines get them all again.
      assert verified.indexnow_at == nil
    after
      RNews.FakeDNS.reset()
    end

    test "rejects A records, which cannot say which site is meant", %{scope: scope} do
      site = site_fixture(scope, %{slug: "acme", custom_domain: "news.acme.com"})

      RNews.FakeDNS.put(%{
        {"news.acme.com", :a} => ["203.0.113.7"],
        {"acme.localhost", :a} => ["203.0.113.7"]
      })

      assert {:error, message} = Sites.verify_domain(scope, site)
      assert message =~ "Replace it with a CNAME"

      RNews.FakeDNS.put(%{{"news.acme.com", :cname} => ["elsewhere.net"]})
      assert {:error, message} = Sites.verify_domain(scope, site)
      assert message =~ "elsewhere.net"
    after
      RNews.FakeDNS.reset()
    end

    test "a CNAME to another site's subdomain does not verify", %{scope: scope} do
      _victim = site_fixture(user_scope_fixture(), %{slug: "victim"})
      squatter = site_fixture(scope, %{slug: "squatter", custom_domain: "news.victim.com"})

      RNews.FakeDNS.put(%{{"news.victim.com", :cname} => ["victim.localhost"]})
      assert {:error, message} = Sites.verify_domain(scope, squatter)
      assert message =~ "victim.localhost"
      assert Sites.site_for_host("news.victim.com") == nil
    after
      RNews.FakeDNS.reset()
    end

    test "only one site can hold a verified domain", %{scope: scope} do
      first = site_fixture(scope, %{slug: "first", custom_domain: "news.acme.com"})
      other_scope = user_scope_fixture()
      second = site_fixture(other_scope, %{slug: "second", custom_domain: "news.acme.com"})

      RNews.FakeDNS.put(%{{"news.acme.com", :cname} => ["first.localhost"]})
      assert {:ok, _} = Sites.verify_domain(scope, first)

      RNews.FakeDNS.put(%{{"news.acme.com", :cname} => ["second.localhost"]})
      assert {:error, message} = Sites.verify_domain(other_scope, second)
      assert message =~ "already connected"
    after
      RNews.FakeDNS.reset()
    end

    test "rejects sites owned by someone else", %{scope: scope} do
      site = site_fixture(scope, %{custom_domain: "news.acme.com"})

      assert_raise Ecto.NoResultsError, fn ->
        Sites.verify_domain(user_scope_fixture(), site)
      end
    end
  end

  describe "verify_pending_domains/0" do
    test "verifies recently added domains whose DNS is now in place", %{scope: scope} do
      ready = site_fixture(scope, %{slug: "ready", custom_domain: "news.ready.com"})
      waiting = site_fixture(scope, %{slug: "waiting", custom_domain: "news.waiting.com"})

      RNews.FakeDNS.put(%{{"news.ready.com", :cname} => ["ready.localhost"]})
      assert Sites.verify_pending_domains() == 1

      assert reload(ready).domain_verified_at
      refute reload(waiting).domain_verified_at
      assert Sites.site_for_host("news.ready.com").id == ready.id
    after
      RNews.FakeDNS.reset()
    end
  end
end
