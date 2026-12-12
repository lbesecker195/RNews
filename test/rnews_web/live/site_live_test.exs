defmodule RNewsWeb.SiteLiveTest do
  use RNewsWeb.ConnCase, async: false

  import Phoenix.LiveViewTest
  import RNews.AccountsFixtures

  alias RNews.Sites
  alias RNews.Workers.GenerateArticle

  test "the dashboard requires login", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, ~p"/dashboard")
  end

  describe "signed in" do
    setup :register_and_log_in_user

    test "the standard plan picks two languages and writes 500 words", %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/sites/new")
      box = &~s(#site-form input[type="checkbox"][value="#{&1}"])
      refute has_element?(lv, box.("es") <> "[checked]")
      assert has_element?(lv, "#languages-upgrade")

      lv
      |> form("#site-form", site: %{name: "Wire", translation_locales: ["es", "ja"]})
      |> render_change()

      assert has_element?(lv, box.("fr") <> "[disabled]")
      refute has_element?(lv, box.("es") <> "[disabled]")

      render_change(lv, "validate", %{
        "site" => %{"name" => "Wire", "translation_locales" => ["es", "ja", "fr"]}
      })

      assert has_element?(lv, "#languages-error")

      {:ok, site} = Sites.create_site(scope, %{name: "Wire"})
      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/categories/new")
      assert has_element?(lv, ~s(#category_article_words option[value="500"]))
      refute has_element?(lv, ~s(#category_article_words option[value="1000"]))
    end

    test "Enterprise starts with every language and can write longer articles",
         %{conn: conn, scope: scope} do
      enterprise_user(scope)
      {:ok, lv, _html} = live(conn, ~p"/sites/new")

      for locale <- RNews.Locales.translations(),
          do: assert(has_element?(lv, ~s(#site-form input[value="#{locale}"][checked])))

      refute has_element?(lv, "#languages-upgrade")

      {:ok, site} = Sites.create_site(scope, %{name: "Wire"})
      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/categories/new")
      assert has_element?(lv, ~s(#category_article_words option[value="1000"]))
    end

    test "creates a site, then a category", %{conn: conn, scope: scope} do
      {:ok, lv, _html} = live(conn, ~p"/dashboard")
      assert render(lv) =~ "You have no news sites yet"

      {:ok, lv, _html} = live(conn, ~p"/sites/new")

      assert lv |> form("#site-form", site: %{name: "", slug: "www"}) |> render_change() =~
               "is reserved"

      {:ok, lv, html} =
        lv
        |> form("#site-form",
          site: %{
            name: "Morning Wire",
            slug: "morning-wire",
            custom_domain: "news.wire.com",
            translation_locales: ["es", "ja"]
          }
        )
        |> render_submit()
        |> follow_redirect(conn)

      assert html =~ "New category"
      [site] = Sites.list_sites(scope)
      assert site.translation_locales == ["es", "ja"]
      assert site.custom_domain == "news.wire.com"

      {:ok, _lv, html} =
        lv
        |> form("#category-form",
          category: %{
            name: "Markets",
            keywords_text: "stocks, bonds",
            description: "Stock and bond markets for retail investors.",
            lookback_hours: 12,
            interval_hours: 3
          }
        )
        |> render_submit()
        |> follow_redirect(conn)

      assert html =~ "Markets"
      assert html =~ "stocks"
      assert html =~ "Stock and bond markets for retail investors."
      assert html =~ "12 hours"
      assert html =~ "morning-wire.localhost"
      assert html =~ "/api/categories/markets/articles"
    end

    test "generate now queues a job and live-updates", %{conn: conn, scope: scope} do
      subscribe_user(scope)
      site = site_fixture(scope)
      category = category_fixture(site)

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}")
      html = lv |> element("#category-#{category.id} button", "Generate now") |> render_click()

      assert html =~ "Writing a new Electric Vehicles article"
      assert_enqueued(worker: GenerateArticle, args: %{category_id: category.id})

      article = article_fixture(category, %{title: "Fresh off the press"})
      Sites.record_run(category, :ok)
      assert render(lv) =~ "Fresh off the press"
      assert render(lv) =~ "Published"

      lv
      |> element("#article-#{article.id} button[aria-label='Delete article']")
      |> render_click()

      refute render(lv) =~ "Fresh off the press"
    end

    test "without a subscription, sections are paused and generate now is refused",
         %{conn: conn, scope: scope} do
      site = site_fixture(scope)
      category = category_fixture(site)

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}")
      assert has_element?(lv, "#billing-notice a[href='/billing']")

      html = lv |> element("#category-#{category.id} button", "Generate now") |> render_click()
      assert html =~ "Sections publish once you subscribe"
      refute_enqueued(worker: GenerateArticle)
    end

    test "generate now waits out the interval after a run", %{conn: conn, scope: scope} do
      subscribe_user(scope)
      site = site_fixture(scope)
      category = category_fixture(site, %{interval_hours: 6})
      Sites.record_run(category, :ok)

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}")
      refute has_element?(lv, "#billing-notice")

      html = lv |> element("#category-#{category.id} button", "Generate now") |> render_click()
      assert html =~ "ran recently"
      refute_enqueued(worker: GenerateArticle)
    end

    test "saves an AdSense publisher ID from the pasted snippet", %{conn: conn, scope: scope} do
      site = site_fixture(scope)
      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/settings")

      assert lv |> form("#site-form", site: %{adsense_client: "nope"}) |> render_change() =~
               "must be an AdSense publisher ID"

      lv
      |> form("#site-form",
        site: %{
          adsense_client:
            ~s(<script async src="https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client=ca-pub-3179395830180221" crossorigin="anonymous"></script>)
        }
      )
      |> render_submit()

      assert RNews.Repo.reload!(site).adsense_client == "ca-pub-3179395830180221"
    end

    test "checks DNS for the custom domain", %{conn: conn, scope: scope} do
      site = site_fixture(scope, %{slug: "wire", custom_domain: "news.wire.com"})
      {:ok, lv, html} = live(conn, ~p"/sites/#{site}")
      assert html =~ "wire.localhost"

      assert lv |> element("button", "Check DNS") |> render_click() =~ "No CNAME record"

      RNews.FakeDNS.put(%{{"news.wire.com", :cname} => ["wire.localhost"]})
      html = lv |> element("button", "Check DNS") |> render_click()
      assert html =~ "news.wire.com is live"
      assert html =~ "verified"
    after
      RNews.FakeDNS.reset()
    end

    test "edits and deletes a category", %{conn: conn, scope: scope} do
      site = site_fixture(scope)
      category = category_fixture(site)

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/categories/#{category}/edit")

      {:ok, _lv, html} =
        lv
        |> form("#category-form", category: %{keywords_text: "batteries"})
        |> render_submit()
        |> follow_redirect(conn)

      assert html =~ "batteries"

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/categories/#{category}/edit")

      {:ok, _lv, html} =
        lv |> element("button", "Delete category") |> render_click() |> follow_redirect(conn)

      assert html =~ "deleted"
      assert Sites.list_categories(site) == []
    end

    test "cannot open another user's site", %{conn: conn} do
      other_site = site_fixture(user_scope_fixture())

      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/sites/#{other_site}") end

      assert_raise Ecto.NoResultsError, fn ->
        live(conn, ~p"/sites/#{other_site}/categories/new")
      end
    end
  end
end
