defmodule RNews.Workers.BackfillArticlesTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures
  import RNews.SitesFixtures

  alias RNews.{Budget, News}
  alias RNews.Workers.BackfillArticles

  @moduletag :capture_log

  setup do
    user = user_scope_fixture()
    site = user |> subscribe_user() |> site_fixture(%{translation_locales: ["es"]})
    stub_claude_pipeline()
    stub_article_reader()
    Budget.set_balance(1_000)
    %{user: user, site: site, category: category_fixture(site)}
  end

  # Google News has one story for each of `days`.
  defp stub_days(days) do
    stub_google_news(
      for day <- days do
        %{
          id: "gn-#{day}",
          title: "EV charging milestone number #{Date.to_gregorian_days(day)}",
          publisher: "Electrek",
          publisher_url: "https://electrek.co",
          published_at: DateTime.new!(day, ~T[15:30:00])
        }
      end
    )
  end

  defp run(category, day, target \\ 300, opts \\ []) do
    args = %{category_id: category.id, target: target, before: "2026-03-10", day: day}
    perform_job(BackfillArticles, args, opts)
  end

  defp queued, do: for(job <- all_enqueued(worker: BackfillArticles), do: job.args["day"])

  test "starts with yesterday", %{category: category} do
    assert {:ok, _job} = BackfillArticles.enqueue(category, 300, ~D[2026-03-10])

    assert [%{args: %{"day" => "2026-03-09", "before" => "2026-03-10", "target" => 300}}] =
             all_enqueued(worker: BackfillArticles)

    # A second start changes nothing while the first is under way.
    assert {:ok, %{conflict?: true}} = BackfillArticles.enqueue(category, 300, ~D[2026-03-10])
  end

  test "writes an article dated like its story, then queues the day before",
       %{site: site, category: category} do
    stub_days([~D[2026-03-01], ~D[2026-02-28]])

    assert {:ok, _job} = run(category, "2026-03-01")

    assert [article] = News.list_site_articles(site)
    assert article.google_news_id == "gn-2026-03-01"
    assert article.published_at == ~U[2026-03-01 15:30:00Z]
    assert queued() == ["2026-02-28"]
  end

  test "passes over a day with no stories", %{site: site, category: category} do
    stub_days([])

    assert {:ok, _job} = run(category, "2026-03-05")
    assert News.list_site_articles(site) == []
    assert queued() == ["2026-03-04"]
  end

  test "does not write twice about one day", %{site: site, category: category} do
    stub_days([~D[2026-03-01]])
    article_fixture(category, %{published_at: ~U[2026-03-01 08:00:00Z]})

    assert {:ok, _job} = run(category, "2026-03-01")
    assert [_article] = News.list_site_articles(site)
    assert queued() == ["2026-02-28"]
  end

  test "stops at the target, not counting articles written since it began",
       %{category: category} do
    stub_days([])
    article_fixture(category, %{published_at: ~U[2026-03-02 08:00:00Z]})
    article_fixture(category, %{published_at: ~U[2026-03-10 08:00:00Z]})

    assert {:ok, _job} = run(category, "2026-02-28", 2)
    assert queued() == ["2026-02-27"]

    article_fixture(category, %{published_at: ~U[2026-03-01 08:00:00Z]})
    assert :ok = run(category, "2026-02-27", 2)
    assert queued() == ["2026-02-27"]
  end

  test "stops when it has looked back two years", %{category: category} do
    assert {:cancel, reason} = run(category, "2024-03-01")
    assert reason =~ "no more stories"
  end

  test "stops when the subscription has ended", %{user: user, category: category} do
    subscribe_user(user, "canceled")
    assert {:cancel, reason} = run(category, "2026-03-01")
    assert reason =~ "subscription"
  end

  test "writes only with credit to spare", %{site: site, category: category} do
    stub_days([~D[2026-03-01]])
    Budget.set_balance(1.1 * Budget.rest_of_month().all)

    assert {:snooze, 3600} = run(category, "2026-03-01")
    assert News.list_site_articles(site) == []
  end

  test "catches up on missed days only, without waiting for credit to spare",
       %{site: site, category: category} do
    Budget.set_balance(nil)
    stub_days([~D[2026-03-01], ~D[2026-02-28]])

    assert {:ok, _job} = BackfillArticles.catch_up(category, ~D[2026-03-01], ~D[2026-03-02])
    assert queued() == ["2026-03-02"]

    run = fn day ->
      perform_job(BackfillArticles, %{category_id: category.id, first: "2026-03-01", day: day})
    end

    assert {:ok, _job} = run.("2026-03-01")
    assert [%{published_at: ~U[2026-03-01 15:30:00Z]}] = News.list_site_articles(site)
    assert "2026-02-28" in queued()

    assert :ok = run.("2026-02-28")
    assert [_article] = News.list_site_articles(site)
  end

  test "waits while Claude or Google News is unavailable", %{category: category} do
    stub_days([~D[2026-03-01]])

    stub_claude(fn _request ->
      {400, %{"error" => %{"message" => "Your credit balance is too low"}}}
    end)

    # However long that takes.
    assert {:snooze, 1800} = run(category, "2026-03-01", 300, attempt: 19)

    Budget.set_balance(1_000)
    stub_claude(fn _request -> {400, %{"error" => %{"message" => "unavailable"}}} end)
    assert {:error, reason} = run(category, "2026-03-01", 300, attempt: 19)
    assert reason =~ "Claude API error 400"

    Req.Test.stub(News.GoogleNews, &Plug.Conn.send_resp(&1, 429, ""))
    assert {:error, reason} = run(category, "2026-03-01", 300, attempt: 19)
    assert reason =~ "HTTP 429"
    assert queued() == []
  end

  test "passes over a day whose pages keep failing to load", %{category: category} do
    stub_days([~D[2026-03-01]])
    stub_article_reader(fn _url -> {:error, "the crawler did not finish in time"} end)

    assert {:error, _reason} = run(category, "2026-03-01", 300, attempt: 3)
    assert queued() == []

    assert {:ok, _job} = run(category, "2026-03-01", 300, attempt: 4)
    assert queued() == ["2026-02-28"]
  end
end
