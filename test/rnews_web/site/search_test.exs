defmodule RNewsWeb.Site.SearchTest do
  @moduledoc "What the pages of a news site, its sitemaps and its feeds tell search engines."
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures

  @base "http://acme.localhost:4031"

  setup do
    site =
      site_fixture(user_scope_fixture(), %{
        slug: "acme",
        name: "Acme Gazette",
        tagline: "All about engines",
        translation_locales: ["es", "ja"]
      })

    category = category_fixture(site, %{name: "Electric Vehicles"})
    RNews.Sites.put_category_translations(category, %{"es" => "Vehículos eléctricos"})
    %{site: site, category: category}
  end

  defp article_path(article),
    do: RNewsWeb.Site.Paths.article_path("en", RNews.Repo.preload(article, :category))

  defp page_head(site, path) do
    document = site_conn(site) |> get(path) |> html_response(200) |> LazyHTML.from_document()
    attribute = &(document |> LazyHTML.query(&1) |> LazyHTML.attribute(&2))

    %{
      title: document |> LazyHTML.query("head > title") |> LazyHTML.text(),
      description: attribute.("meta[name='description']", "content") |> List.first(),
      canonical: attribute.("link[rel='canonical']", "href"),
      languages: attribute.("link[rel='alternate'][hreflang]", "hreflang"),
      feed: attribute.("link[type='application/rss+xml']", "href")
    }
  end

  describe "the pages of a list" do
    test "are each their own canonical page", %{site: site, category: category} do
      for _ <- 1..21, do: article_fixture(category)
      path = "/category/electric-vehicles"

      first = page_head(site, path)
      assert first.canonical == [@base <> path]
      assert first.languages == ["en", "es", "ja", "x-default"]
      assert page_head(site, path <> "?page=1").canonical == [@base <> path]

      second = page_head(site, path <> "?page=2")
      assert second.canonical == [@base <> path <> "?page=2"]
      assert second.title == first.title <> " · Page 2"
      # Page 2 in Spanish has other articles.
      assert second.languages == []
    end

    test "past the last one lead to the first", %{site: site, category: category} do
      article_fixture(category)
      path = "/category/electric-vehicles"
      assert site_conn(site) |> get(path <> "?page=2") |> redirected_to(302) == path
    end
  end

  describe "titles and descriptions" do
    test "of the front page say what the site covers", %{site: site, category: category} do
      category_fixture(site, %{name: "Batteries", position: 1})
      article_fixture(category, %{title: "Charging gets cheaper"})

      page = page_head(site, "/")
      assert page.title == "Latest news: Electric Vehicles, Batteries · Acme Gazette"
      assert page.description == "All about engines · Charging gets cheaper"

      page = page_head(site, "/es")
      assert page.title == "Últimas noticias: Vehículos eléctricos, Batteries · Acme Gazette"

      site
      |> Ecto.Changeset.change(home_titles: %{"en" => "Car News in {languages} Languages"})
      |> RNews.Repo.update!()

      assert page_head(site, "/").title == "Car News in 3 Languages · Acme Gazette"
    end

    test "of a category are its first search phrase and newest headlines", %{
      site: site,
      category: category
    } do
      path = "/category/electric-vehicles"
      assert page_head(site, path).title == "Latest news: Electric Vehicles · Acme Gazette"

      {:ok, 2} =
        RNews.Sites.put_headline_keywords(category, "en", ["Latest EV news today", "Two"])

      long = String.duplicate("word ", 30)
      article_fixture(category, %{title: long})
      article_fixture(category, %{title: "Second"})
      article_fixture(category, %{title: "First"})

      page = page_head(site, path)
      assert page.title == "Latest EV news today · Acme Gazette"

      assert page.description ==
               "The latest Electric Vehicles news from Acme Gazette. First · Second"

      html = site_conn(site) |> get(path) |> html_response(200) |> LazyHTML.from_document()

      assert html |> LazyHTML.query("h1") |> LazyHTML.text() |> String.trim() ==
               "Latest EV news today"
    end
  end

  describe "a category's archive" do
    setup %{category: category} do
      november =
        article_fixture(category, %{title: "Old", published_at: ~U[2026-11-30 23:59:59Z]})

      december =
        article_fixture(category, %{title: "New", published_at: ~U[2026-12-01 00:00:00Z]})

      translation_fixture(december, "es", %{title: "Nuevo"})
      %{november: november, december: december}
    end

    test "has a page for each month", %{site: site, november: november, december: december} do
      path = "/category/electric-vehicles/2026-12"
      html = site_conn(site) |> get(path) |> html_response(200)
      document = LazyHTML.from_document(html)
      heading = LazyHTML.query(document, "h1 > a[href='']")

      assert heading |> LazyHTML.text() |> String.trim() ==
               "Electric Vehicles news: December 2026"

      assert html =~ article_path(december)
      refute html =~ article_path(november)

      links = LazyHTML.query(document, "#archive a")
      assert LazyHTML.attribute(links, "href") == [path, "/category/electric-vehicles/2026-11"]
      assert LazyHTML.attribute(links, "aria-current") == ["page"]

      page = page_head(site, path)
      assert page.title == "Electric Vehicles news: December 2026 · Acme Gazette"
      assert page.description == "Electric Vehicles news: December 2026 · New"
      assert page.canonical == [@base <> path]
      # There is nothing in Japanese yet.
      assert page.languages == ["en", "es", "x-default"]
    end

    test "is linked from the category and is in the sitemaps", %{site: site} do
      html = site_conn(site) |> get("/es/category/electric-vehicles") |> html_response(200)
      links = html |> LazyHTML.from_document() |> LazyHTML.query("#archive a")
      assert LazyHTML.attribute(links, "href") == ["/es/category/electric-vehicles/2026-12"]
      assert links |> LazyHTML.text() |> String.trim() == "diciembre de 2026"

      xml = site_conn(site) |> get("/sitemaps/en.xml") |> response(200)

      for month <- ~w(2026-11 2026-12),
          do: assert(xml =~ "electric-vehicles/#{month}</loc><lastmod>")

      xml = site_conn(site) |> get("/sitemaps/es.xml") |> response(200)
      assert xml =~ "/es/category/electric-vehicles/2026-12</loc>"
      refute xml =~ "2026-11"
    end

    test "leads to the category for a month without articles", %{site: site, category: category} do
      for month <- ~w(2026-10 2026-13 nope) do
        assert site_conn(site)
               |> get("/category/electric-vehicles/#{month}")
               |> redirected_to(301) == "/category/electric-vehicles"
      end

      {:ok, _} = RNews.Sites.update_category(category, %{slug: "cars"})

      assert site_conn(site)
             |> get("/es/category/electric-vehicles/2026-12")
             |> redirected_to(301) == "/es/category/cars/2026-12"
    end

    test "names the month in every language" do
      for locale <- RNews.Locales.all() do
        names = for m <- 1..12, do: RNews.Locales.month_year(locale, Date.new!(2026, m, 1))
        assert length(Enum.uniq(names)) == 12
        assert Enum.all?(names, &(&1 =~ "2026"))
      end
    end
  end

  describe "sitemaps" do
    test "say when the front page, a category and a guide changed", %{
      site: site,
      category: category
    } do
      article_fixture(category)
      |> Ecto.Changeset.change(updated_at: ~U[2026-12-01 10:00:00Z])
      |> RNews.Repo.update!()

      xml = site_conn(site) |> get("/sitemaps/en.xml") |> response(200)
      lastmod = "<lastmod>2026-12-01T10:00:00Z</lastmod>"
      assert xml =~ "<loc>#{@base}/</loc>#{lastmod}"
      assert xml =~ "<loc>#{@base}/category/electric-vehicles</loc>#{lastmod}"
    end

    test "there is one for the news of the last two days", %{site: site, category: category} do
      new = article_fixture(category, %{title: "Charging & parking"})
      translation_fixture(new, "es", %{title: "Carga y aparcamiento"})
      old = DateTime.add(DateTime.utc_now(:second), -3, :day)
      article_fixture(category, %{title: "Last week", published_at: old})

      assert site_conn(site) |> get("/sitemap.xml") |> response(200) =~
               "<loc>#{@base}/sitemaps/news.xml</loc>"

      conn = site_conn(site) |> get("/sitemaps/news.xml")
      assert get_resp_header(conn, "content-type") == ["application/xml; charset=utf-8"]
      xml = response(conn, 200)
      assert xml =~ ~s(xmlns:news="http://www.google.com/schemas/sitemap-news/0.9")
      assert xml =~ "<loc>#{@base}#{article_path(new)}</loc>"
      assert xml =~ "<news:title>Charging &amp; parking</news:title>"
      assert xml =~ "<news:language>es</news:language>"
      assert xml =~ "<news:title>Carga y aparcamiento</news:title>"
      assert xml =~ DateTime.to_iso8601(new.published_at)
      refute xml =~ "Last week"
      # It has no Japanese translation.
      refute xml =~ "<news:language>ja</news:language>"
    end
  end

  describe "feeds" do
    test "have the newest articles of the site or a category, by language", %{
      site: site,
      category: category
    } do
      other = category_fixture(site, %{name: "Batteries", interval_hours: 48})
      cars = article_fixture(category, %{title: "Cars & vans", summary: "About <both>."})
      cells = article_fixture(other, %{title: "Cells"})
      translation_fixture(cars, "es", %{title: "Coches"})

      feed = fn path -> site_conn(site) |> get(path) |> response(200) end

      xml = feed.("/rss.xml")
      assert xml =~ "<title>Acme Gazette</title>"
      assert xml =~ "<title>Cars &amp; vans</title><link>#{@base}#{article_path(cars)}</link>"
      assert xml =~ "About &lt;both&gt;."
      assert xml =~ "<link>#{@base}#{article_path(cells)}</link>"
      assert xml =~ Calendar.strftime(cars.published_at, "%a, %d %b %Y %H:%M:%S GMT")

      xml = feed.("/category/electric-vehicles/rss.xml")
      assert xml =~ "Cars &amp; vans"
      refute xml =~ "Cells"

      for path <- ["/es/rss.xml", "/es/category/electric-vehicles/rss.xml"] do
        xml = feed.(path)
        assert xml =~ "<language>es</language>"
        assert xml =~ "Coches"
        refute xml =~ "Cells"
      end

      for path <- ["/fr/rss.xml", "/category/nope/rss.xml"],
          do: assert(site_conn(site) |> get(path) |> response(404))
    end

    test "are named in the head of the pages that have one", %{site: site, category: category} do
      article = article_fixture(category)
      assert page_head(site, "/").feed == ["/rss.xml"]
      assert page_head(site, "/es").feed == ["/es/rss.xml"]
      path = "/es/category/electric-vehicles"
      assert page_head(site, path).feed == [path <> "/rss.xml"]
      assert page_head(site, article_path(article)).feed == []
    end
  end
end
