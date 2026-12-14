defmodule RNews.Workers.AddLanguageTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures
  import RNews.SitesFixtures

  alias RNews.Sites
  alias RNews.Workers.{AddLanguage, TranslateArticles, TranslateHeadlineKeywords}

  setup do
    site = site_fixture(subscribe_user(user_scope_fixture()), %{translation_locales: ["es"]})
    category = category_fixture(site)
    articles = for _ <- 1..10, do: article_fixture(category)
    other = user_scope_fixture() |> subscribe_user() |> site_fixture() |> category_fixture()
    article_fixture(other)
    # Creating them queued jobs of their own.
    Repo.delete_all(Oban.Job)
    %{site: site, category: category, articles: articles}
  end

  test "has the site's articles translated first", %{site: site, articles: [done | rest]} do
    translation_fixture(done, "sw")

    assert {:ok, _job} = perform_job(AddLanguage, %{site_id: site.id, locale: "sw"})

    assert [%{args: %{"translations" => names}}] = all_enqueued(worker: TranslateArticles)
    assert Enum.sort(names) == rest |> Enum.map(&"#{&1.id}-sw") |> Enum.sort()

    assert_enqueued(
      worker: AddLanguage,
      args: %{site_id: site.id, locale: "sw", last_id: List.last(rest).id}
    )

    assert locales(site) == ["es"]
  end

  test "waits until nine in ten are translated", %{site: site, articles: articles} do
    for article <- Enum.take(articles, 8), do: translation_fixture(article, "sw")

    assert {:snooze, _} = perform_job(AddLanguage, waiting(site, articles))
    assert locales(site) == ["es"]
  end

  test "then switches the language on", %{site: site, category: category, articles: articles} do
    for article <- Enum.take(articles, 9), do: translation_fixture(article, "sw")
    old = ~U[2026-01-01 00:00:00Z]
    Repo.update_all(RNews.News.ArticleTranslation, set: [updated_at: old])
    args = waiting(site, articles)
    written_since = article_fixture(category)
    Repo.delete_all(Oban.Job)

    assert :ok = perform_job(AddLanguage, args)
    assert locales(site) == ["es", "sw"]

    # The one that failed was tried often enough. The new one was not yet.
    assert [%{args: %{"translations" => names}}] = all_enqueued(worker: TranslateArticles)
    assert names == ["#{written_since.id}-sw"]

    assert_enqueued(
      worker: TranslateHeadlineKeywords,
      args: %{category_id: category.id, locale: "sw", backfill: true}
    )

    # So that IndexNow sends their pages, which did not exist until now.
    assert [_ | _] = changed = RNews.News.list_for_sitemap(site, "sw", DateTime.add(old, 1))
    assert length(changed) == 9
  end

  test "a site without articles gets the language at once" do
    site = site_fixture(subscribe_user(user_scope_fixture()), %{translation_locales: []})

    assert {:ok, %{args: args}} = perform_job(AddLanguage, %{site_id: site.id, locale: "sw"})
    assert :ok = perform_job(AddLanguage, args)
    assert locales(site) == ["sw"]
  end

  test "does nothing for a language the site has", %{site: site} do
    assert {:cancel, _} = perform_job(AddLanguage, %{site_id: site.id, locale: "es"})
    refute_enqueued(worker: TranslateArticles)
  end

  test "takes only languages RNews has, once each", %{site: site} do
    assert {:error, _} = AddLanguage.enqueue(site, "xx")
    assert {:ok, %{conflict?: false}} = AddLanguage.enqueue(site, "sw")
    assert {:ok, %{conflict?: true}} = AddLanguage.enqueue(site, "sw")
    assert {:ok, %{conflict?: false}} = AddLanguage.enqueue(site, "ha")
  end

  defp waiting(site, articles),
    do: %{site_id: site.id, locale: "sw", last_id: List.last(articles).id}

  defp locales(site), do: Repo.get!(Sites.Site, site.id).translation_locales
end
