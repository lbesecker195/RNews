defmodule RNews.IndexNowTest do
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures

  alias RNews.{IndexNow, Repo}
  alias RNews.News.Tags
  alias RNews.Workers.SubmitIndexNow

  setup do
    site =
      site_fixture(user_scope_fixture(), %{
        slug: "acme",
        name: "Acme",
        translation_locales: ["es", "ja"]
      })

    category = category_fixture(site, %{name: "Science"})
    test_pid = self()

    Req.Test.stub(IndexNow, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:sent, conn.host <> conn.request_path, Jason.decode!(raw)})
      Plug.Conn.send_resp(conn, 202, "")
    end)

    %{site: site, category: category}
  end

  test "sends the pages of tags", %{site: site, category: category} do
    for n <- 1..3 do
      article = category |> article_fixture() |> saved_ago(10)
      if n < 3, do: article |> translation_fixture("es") |> saved_ago(10)
      Tags.put_tags(article, ["Comets"])
    end

    {:ok, _} = site |> Tags.get_tag("comets") |> Tags.put_page_keyword(["Types of Comets"])

    for locale <- ["en", "es"] do
      Tags.get_tag(site, "comets").id
      |> Tags.put_keywords(locale, %{name: "Comets", phrases: []})
      |> saved_ago(10)
    end

    # Only two of its articles are in Spanish.
    assert IndexNow.submit(site) == {:ok, 6}
    assert_received {:sent, _, %{"urlList" => urls}}
    assert Enum.filter(urls, &(&1 =~ "comets")) == ["http://acme.localhost:4031/types-of-comets"]

    # Again once it has its guide.
    guide = %{title: "Types of Comets", summary: "Two.", body: "Text."}
    site |> Tags.get_tag("comets") |> then(&Tags.put_guide(&1.id, "en", guide)) |> saved_ago(2)
    five_minutes_ago = DateTime.add(DateTime.utc_now(:second), -5, :minute)
    assert IndexNow.submit(%{site | indexnow_at: five_minutes_ago}) == {:ok, 1}
    assert_received {:sent, _, %{"urlList" => ["http://acme.localhost:4031/types-of-comets"]}}
  end

  test "sends every page once, then the new and changed ones", %{site: site, category: category} do
    article = category |> article_fixture(%{title: "Comet seen"}) |> saved_ago(10)
    article |> translation_fixture("es") |> saved_ago(10)

    assert IndexNow.submit(site) == {:ok, 2}
    assert_received {:sent, "api.indexnow.org/indexnow", body}

    date = Date.to_iso8601(DateTime.to_date(article.published_at))
    base = "http://acme.localhost:4031"
    key = IndexNow.key(site)

    assert body == %{
             "host" => "acme.localhost",
             "key" => key,
             "keyLocation" => "#{base}/#{key}.txt",
             # Not the Japanese page, which does not exist yet.
             "urlList" => [
               "#{base}/en/science/comet-seen/#{date}",
               "#{base}/es/science/comet-seen/#{date}"
             ]
           }

    # Nothing is new, so nothing is sent.
    assert IndexNow.submit(Repo.reload!(site)) == {:ok, 0}
    refute_received {:sent, _, _}

    # As if that was five minutes ago, and the Japanese came after it.
    sent_ago(site, 5)
    article |> translation_fixture("ja") |> saved_ago(3)

    assert IndexNow.submit(Repo.reload!(site)) == {:ok, 1}
    assert_received {:sent, _, %{"urlList" => [url]}}
    assert url == "#{base}/ja/science/comet-seen/#{date}"
  end

  test "sends the same pages again after an error", %{site: site, category: category} do
    category |> article_fixture() |> saved_ago(10)
    Req.Test.stub(IndexNow, &Plug.Conn.send_resp(&1, 429, "Too many requests"))

    assert IndexNow.submit(site) == {:error, {429, "Too many requests"}}
    assert Repo.reload!(site).indexnow_at == nil
  end

  test "the worker sends every site's pages, and leaves their updated_at alone", %{
    site: site,
    category: category
  } do
    category |> article_fixture() |> saved_ago(10)
    site |> Ecto.Changeset.change(updated_at: ~U[2026-01-01 00:00:00Z]) |> Repo.update!()

    assert :ok = SubmitIndexNow.perform(%Oban.Job{})
    assert_received {:sent, _, %{"host" => "acme.localhost"}}

    site = Repo.reload!(site)
    assert site.indexnow_at
    assert site.updated_at == ~U[2026-01-01 00:00:00Z]
  end

  test "each site shows its own key", %{site: site} do
    other = site_fixture(user_scope_fixture(), %{slug: "other", name: "Other"})
    key = IndexNow.key(site)

    assert key =~ ~r/^indexnow-[0-9a-f]{32}$/
    assert site_conn(site) |> get("/#{key}.txt") |> text_response(200) == key
    assert other |> site_conn() |> get("/#{key}.txt") |> response(404)
    assert site_conn(site) |> get("/indexnow-nope.txt") |> response(404)
  end

  defp saved_ago(record, minutes),
    do: record |> Ecto.Changeset.change(updated_at: ago(minutes)) |> Repo.update!()

  defp sent_ago(site, minutes),
    do:
      site |> Repo.reload!() |> Ecto.Changeset.change(indexnow_at: ago(minutes)) |> Repo.update!()

  defp ago(minutes), do: DateTime.add(DateTime.utc_now(:second), -minutes, :minute)
end
