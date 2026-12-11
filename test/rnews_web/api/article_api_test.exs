defmodule RNewsWeb.ArticleAPITest do
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures

  setup do
    site = site_fixture(user_scope_fixture(), %{slug: "acme", translation_locales: ["es"]})
    category = category_fixture(site, %{name: "Politics"})
    other = category_fixture(site, %{name: "Sports"})

    articles =
      for n <- 1..3 do
        article_fixture(category, %{
          title: "Story #{n}",
          published_at: DateTime.add(~U[2026-12-01 00:00:00Z], n, :hour)
        })
      end

    article_fixture(other, %{title: "Sports story"})
    %{site: site, articles: articles}
  end

  test "returns the newest N articles of a category on the site host", %{
    site: site,
    articles: [_, a2, a3]
  } do
    conn = site_conn(site) |> get("/api/categories/politics/articles?limit=2")

    assert get_resp_header(conn, "access-control-allow-origin") == ["*"]
    body = json_response(conn, 200)

    assert body["category"] == %{"slug" => "politics", "name" => "Politics"}
    assert body["count"] == 2
    assert Enum.map(body["articles"], & &1["id"]) == [a3.id, a2.id]

    [first | _] = body["articles"]
    assert first["url"] == "http://acme.localhost:4031/en/politics/story-3/2026-12-01"
    assert a3.slug == "story-3"
    assert ["First paragraph " <> _, "Second paragraph."] = first["paragraphs"]
    assert first["source"]["name"] == "Example News"
    assert first["locale"] == "en"
  end

  test "returns translations, flagging ones that are not ready", %{site: site, articles: [a1 | _]} do
    translation_fixture(a1, "es", %{title: "Historia 1"})

    body =
      site_conn(site)
      |> get("/api/categories/politics/articles?locale=es&limit=50")
      |> json_response(200)

    by_id = Map.new(body["articles"], &{&1["id"], &1})

    assert by_id[a1.id]["title"] == "Historia 1"
    assert by_id[a1.id]["translated"] == true
    assert by_id[a1.id]["url"] =~ "/es/politics/story-1/2026-12-01"
    assert Enum.count(body["articles"], &(&1["translated"] == false)) == 2
  end

  test "the dashboard host serves the same API by site slug", %{articles: [_, _, a3]} do
    body =
      build_conn()
      |> get("/api/v1/sites/acme/categories/politics/articles?limit=1")
      |> json_response(200)

    assert [%{"id" => id}] = body["articles"]
    assert id == a3.id
  end

  test "rejects bad parameters", %{site: site} do
    assert %{"error" => "limit must" <> _} =
             site_conn(site)
             |> get("/api/categories/politics/articles?limit=0")
             |> json_response(400)

    assert %{"error" => "locale must" <> _} =
             site_conn(site)
             |> get("/api/categories/politics/articles?locale=fr")
             |> json_response(400)

    assert site_conn(site) |> get("/api/categories/nope/articles") |> json_response(404)

    assert build_conn()
           |> get("/api/v1/sites/nope/categories/politics/articles")
           |> json_response(404)
  end

  test "lists categories", %{site: site} do
    body = site_conn(site) |> get("/api/categories") |> json_response(200)
    assert Enum.map(body["categories"], & &1["slug"]) == ["politics", "sports"]
    assert body["locales"] == ["en", "es"]
  end

  test "the TLS ask endpoint only approves news site hosts", %{site: site} do
    assert build_conn() |> get("/api/tls/allowed?domain=acme.localhost") |> response(200)
    assert build_conn() |> get("/api/tls/allowed?domain=unknown.example.com") |> response(404)

    site = site |> Ecto.Changeset.change(custom_domain: "news.acme.com") |> RNews.Repo.update!()
    assert build_conn() |> get("/api/tls/allowed?domain=news.acme.com") |> response(404)

    site
    |> Ecto.Changeset.change(domain_verified_at: DateTime.utc_now(:second))
    |> RNews.Repo.update!()

    assert build_conn() |> get("/api/tls/allowed?domain=news.acme.com") |> response(200)
  end
end
