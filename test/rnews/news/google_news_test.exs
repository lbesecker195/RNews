defmodule RNews.News.GoogleNewsTest do
  use ExUnit.Case, async: true

  import RNews.SitesFixtures

  alias RNews.News.GoogleNews
  alias RNews.Sites.Category

  doctest GoogleNews

  test "search_url/2 builds an OR query with the right window" do
    assert GoogleNews.search_url(["AI"], 6) =~ "q=AI+when%3A6h"

    assert GoogleNews.search_url(["AI", "machine learning"], 168) =~
             "q=%28AI+OR+%22machine+learning%22%29+when%3A7d"

    assert GoogleNews.search_url(["AI"], ~D[2026-02-28]) =~
             "q=AI+after%3A2026-02-28+before%3A2026-03-01&"
  end

  test "fetch/2 parses items and drops ones outside the window" do
    now = ~U[2026-12-09 12:00:00Z]

    stub_google_news([
      %{
        id: "a",
        title: "Fresh & new",
        publisher: "Electrek",
        publisher_url: "https://electrek.co",
        published_at: ~U[2026-12-09 10:00:00Z]
      },
      %{
        id: "b",
        title: "Old story",
        publisher: "Reuters",
        publisher_url: "https://www.reuters.com",
        published_at: ~U[2026-12-07 10:00:00Z]
      }
    ])

    category = %Category{keywords: ["EV"], lookback_hours: 24}
    assert {:ok, [item]} = GoogleNews.fetch(category, now)
    assert item.title == "Fresh & new"
    assert item.publisher == "Electrek"
    assert item.id == "a"
    assert item.published_at == ~U[2026-12-09 10:00:00Z]
    assert GoogleNews.Item.domain(item) == "electrek.co"
  end

  test "fetch_day/2 keeps only the items of that day" do
    stub_google_news(
      for {id, time} <- [
            {"before", ~U[2026-02-09 23:59:59Z]},
            {"morning", ~U[2026-02-10 00:00:00Z]},
            {"evening", ~U[2026-02-10 23:59:59Z]},
            {"after", ~U[2026-02-11 00:00:00Z]}
          ] do
        %{
          id: id,
          title: "Story #{id}",
          publisher: "Electrek",
          publisher_url: "https://electrek.co",
          published_at: time
        }
      end
    )

    assert {:ok, items} = GoogleNews.fetch_day(%Category{keywords: ["EV"]}, ~D[2026-02-10])
    assert Enum.map(items, & &1.id) == ["morning", "evening"]
  end

  test "fetch_day/2 splits a long list of keywords, as Google ignores the dates of a long search" do
    day = ~D[2026-02-10]
    keywords = for i <- 1..10, do: "long keyword #{i}"
    test_pid = self()

    item = fn id ->
      %{
        id: id,
        title: "Story #{id}",
        publisher: "Electrek",
        publisher_url: "https://electrek.co",
        published_at: ~U[2026-02-10 10:00:00Z]
      }
    end

    Req.Test.stub(GoogleNews, fn conn ->
      query = URI.decode_query(conn.query_string)["q"]
      send(test_pid, {:query, query})
      own = if query =~ "keyword 1\"", do: "first", else: "second"
      Plug.Conn.send_resp(conn, 200, google_news_rss([item.(own), item.("both")]))
    end)

    assert {:ok, items} = GoogleNews.fetch_day(%Category{keywords: keywords}, day)
    assert Enum.map(items, & &1.id) == ["first", "second", "both"]

    assert_received {:query, first}
    assert_received {:query, second}
    refute_received {:query, _}
    assert first =~ ~s|"long keyword 5") after:2026-02-10 before:2026-02-11|
    assert second =~ ~s|("long keyword 6" OR|
  end

  test "fetch/2 reports HTTP errors" do
    Req.Test.stub(GoogleNews, &Plug.Conn.send_resp(&1, 503, "busy"))

    assert {:error, "Google News answered HTTP 503"} =
             GoogleNews.fetch(%Category{keywords: ["x"], lookback_hours: 1})
  end

  test "parse/1 rejects non-RSS" do
    assert {:error, _} = GoogleNews.parse("<html><body>nope</body></html>")
    assert {:error, _} = GoogleNews.parse("not xml at all <")
  end
end
