defmodule RNewsWeb.PublicSiteTest do
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures

  setup do
    scope = user_scope_fixture()

    site =
      site_fixture(scope, %{
        slug: "acme",
        name: "Acme Gazette",
        custom_domain: "news.acme.com",
        accent_color: "#0055aa",
        header_links_text: "Shop | https://shop.acme.com",
        translation_locales: ["es", "ja"]
      })

    category = category_fixture(site, %{name: "Electric Vehicles"})
    RNews.Sites.put_category_translations(category, %{"es" => "Vehículos eléctricos"})

    article =
      article_fixture(category, %{title: "Charging gets cheaper", body: "Para one.\n\nPara two."})

    %{site: site, category: category, article: article}
  end

  test "the front page shows the masthead, menu, languages and articles", %{
    site: site,
    article: article
  } do
    html = site_conn(site) |> get("/") |> html_response(200)

    assert html =~ "Acme Gazette"
    assert html =~ "--site-accent: #0055aa"
    assert html =~ ~s(href="/category/electric-vehicles")
    assert html =~ "https://shop.acme.com"
    assert html =~ ~s(href="#{article_path(article)}")
    assert html =~ ~s(href="/es")
    assert html =~ ~s(href="/ja")
    refute html =~ ~s(href="/fr")
    assert html =~ ~s(rel="canonical" href="http://acme.localhost:4031/")
    assert html =~ ~s(hreflang="es" href="http://acme.localhost:4031/es")
    refute html =~ "csrf-token"
    refute html =~ "app.js"
  end

  test "the H1 of every page links to the page itself", %{site: site, article: article} do
    for {path, status, text} <- [
          {"/", 200, "Acme Gazette"},
          {"/es", 200, "Acme Gazette"},
          {article_path(article), 200, "Charging gets cheaper"},
          {"/category/electric-vehicles", 200, "Electric Vehicles"},
          {"/es/category/electric-vehicles", 200, "Vehículos eléctricos"}
        ] do
      document = site_conn(site) |> get(path) |> html_response(status) |> LazyHTML.from_document()
      assert Enum.count(LazyHTML.query(document, "h1")) == 1
      link = LazyHTML.query(document, "h1 > a")
      assert LazyHTML.attribute(link, "href") == [""]
      assert link |> LazyHTML.text() |> String.trim() == text
    end
  end

  test "a custom domain serves the site only once it is verified", %{site: site} do
    conn = %{build_conn() | host: "news.acme.com"} |> get("/")
    refute html_response(conn, 200) =~ "Acme Gazette"

    site
    |> Ecto.Changeset.change(domain_verified_at: DateTime.utc_now(:second))
    |> RNews.Repo.update!()

    conn = %{build_conn() | host: "news.acme.com"} |> get("/")
    assert html_response(conn, 200) =~ "Acme Gazette"
    assert get_resp_cookies(conn) == %{}
  end

  test "the Spanish edition has translated menus and chrome, and only translated articles",
       %{site: site, article: article} do
    html = site_conn(site) |> get("/es") |> html_response(200)
    assert html =~ ~s(lang="es" dir="ltr" data-theme="light")
    assert html =~ "Vehículos eléctricos"
    assert html =~ "Inicio"
    refute html =~ article.slug

    html = site_conn(site) |> get("/es/category/electric-vehicles") |> html_response(200)
    refute html =~ article.slug

    translation_fixture(article, "es", %{title: "La carga se abarata", body: "Uno.\n\nDos."})

    for path <- ["/es", "/es/category/electric-vehicles"] do
      html = site_conn(site) |> get(path) |> html_response(200)
      assert html =~ ~s(href="#{article_path(article, "es")}"), path
    end

    html = site_conn(site) |> get(article_path(article, "es")) |> html_response(200)
    assert html =~ "La carga se abarata"
    assert html =~ "Cada artículo se redacta a partir de información publicada."
    assert html =~ ~s("@type":"NewsArticle")
  end

  test "an article leads to its category until it is translated", %{site: site, article: article} do
    category = "/es/category/electric-vehicles"

    for path <- [article_path(article, "es"), "/es/article/#{article.slug}"] do
      assert site_conn(site) |> get(path) |> redirected_to(302) == category
    end

    assert site_conn(site)
           |> get(article_path(article, "es") <> "?utm_source=x")
           |> redirected_to() ==
             category <> "?utm_source=x"

    # Search engines only learn of the languages it has. Readers can switch to
    # its category in the others.
    translation_fixture(article, "ja", %{title: "充電が安くなる"})
    html = site_conn(site) |> get(article_path(article)) |> html_response(200)
    document = LazyHTML.from_document(html)

    assert document |> LazyHTML.query("link[rel='alternate']") |> LazyHTML.attribute("hreflang") ==
             ["en", "ja", "x-default"]

    assert document |> LazyHTML.query("#language-menu a") |> LazyHTML.attribute("href") ==
             [article_path(article), category, article_path(article, "ja")]
  end

  test "a translated category counts only its translated articles", %{
    site: site,
    category: category,
    article: article
  } do
    translation_fixture(article, "es")
    for n <- 1..20, do: article_fixture(category, %{title: "Story number #{n}"})

    assert site_conn(site) |> get("/category/electric-vehicles") |> html_response(200) =~
             "?page=2"

    refute site_conn(site) |> get("/es/category/electric-vehicles") |> html_response(200) =~
             "?page="
  end

  test "category and article pages", %{site: site, article: article} do
    html = site_conn(site) |> get("/category/electric-vehicles") |> html_response(200)
    assert html =~ "Charging gets cheaper"

    html = site_conn(site) |> get(article_path(article)) |> html_response(200)
    assert html =~ ~r{<p[^>]*>Para one.</p>}
    refute html =~ "Example News"

    # Pages never link to other people's sites, or name the source's address.
    refute html =~ article.source_url
    links = html |> LazyHTML.from_document() |> LazyHTML.query("a[href^='http']")

    # "Powered by", and the site's own header link.
    assert LazyHTML.attribute(links, "href") == [
             RNewsWeb.Endpoint.url() <> "/",
             "https://shop.acme.com"
           ]
  end

  test "an address without a page leads to its category, or to the front page", %{site: site} do
    for {from, to} <- [
          {"/nope", "/"},
          {"/category/nope", "/"},
          {"/article/nope?utm_source=x", "/?utm_source=x"},
          {"/a/b/c/d", "/"},
          {"/index.php", "/"},
          {"/es/nope", "/es"},
          {"/es/a/b/c", "/es"},
          # A language the site does not have.
          {"/fr", "/"},
          {"/fr/category/electric-vehicles", "/category/electric-vehicles"},
          # The category is a part of the address, or among its words.
          {"/electric-vehicles", "/category/electric-vehicles"},
          {"/Electric_Vehicles/", "/category/electric-vehicles"},
          {"/es/electric-vehicles/nope/2026-12-11", "/es/category/electric-vehicles"},
          {"/ja/blog/best-electric-vehicles-of-2026.html", "/ja/category/electric-vehicles"},
          {"/electric-bikes", "/"}
        ] do
      assert site_conn(site) |> get(from) |> redirected_to(301) == to, from
    end
  end

  test "files, hidden paths and the API are 404s, not redirects", %{site: site} do
    for path <- ["/logo.png", "/electric-vehicles/x.js", "/.env", "/.well-known/nope", "/api/x"] do
      assert site_conn(site) |> get(path) |> html_response(404) =~ "Page not found", path
    end
  end

  test "a missing page's category is the one named most clearly", %{site: site} do
    [_ai, _us, health] =
      for name <- ["AI", "US", "Health"],
          do: category_fixture(site, %{name: name, interval_hours: 48})

    {:ok, _} = RNews.Sites.update_category(health, %{slug: "wellness"})

    for {from, to} <- [
          {"/news/ai-in-health", "/category/ai"},
          {"/ai-doctors/health", "/category/wellness"},
          {"/en/us/nope", "/category/us"},
          # The word "us" and an old slug in a headline say little.
          {"/about-us", "/"},
          {"/health-tips", "/"}
        ] do
      assert site_conn(site) |> get(from) |> redirected_to(301) == to, from
    end
  end

  test "an article links to related ones in its own language", %{
    site: site,
    category: category,
    article: article
  } do
    article = days_old(article, 2)
    target = article_fixture(category, %{title: "Tesla opens a plant"})
    weak = article_fixture(category, %{title: "A little like it"})

    for id <- [target.id, weak.id], do: link(article, id)

    translation_fixture(article, "es", %{body: "Primero.\n\nCrece Tesla, dicen."})
    translation_fixture(target, "es", %{title: "Tesla abre una planta"})

    html = site_conn(site) |> get(article_path(article, "es")) |> html_response(200)

    assert html =~
             ~r{<p[^>]*><a[^>]* href="#{article_path(target, "es")}"[^>]*>Crece Tesla</a>, dicen.</p>}

    # Its Spanish is not ready, so the Spanish page does not link to it.
    refute html =~ "Lea también"

    html = site_conn(site) |> get(article_path(article)) |> html_response(200)
    assert html =~ "Read also"
  end

  test "an article links to others once it is a day old", %{
    site: site,
    category: category,
    article: article
  } do
    target = article_fixture(category, %{title: "Tesla opens a plant"})
    link(article, target.id)
    newer = article_fixture(category, %{title: "Something else entirely"})

    links_in_text = fn article ->
      site_conn(site)
      |> get(article_path(article))
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("main > article p a")
      |> LazyHTML.attribute("href")
    end

    assert links_in_text.(article) == []

    # Below it, the newest in its category, as before.
    html = site_conn(site) |> get(article_path(article)) |> html_response(200)
    assert html =~ ~s(href="#{article_path(newer)}")

    article = days_old(article, 1)
    assert article_path(target) in links_in_text.(article)
  end

  test "a translated article links to the English one", %{site: site, article: article} do
    translation_fixture(article, "es", %{title: "La carga se abarata"})

    link = fn path ->
      site_conn(site)
      |> get(path)
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("#english-version a")
    end

    english = link.(article_path(article, "es"))
    assert LazyHTML.attribute(english, "href") == [article_path(article)]
    assert LazyHTML.attribute(english, "hreflang") == ["en"]
    assert LazyHTML.text(english) =~ "Charging gets cheaper"

    assert Enum.empty?(link.(article_path(article)))
  end

  test "a search phrase with the current year is above an article's headline", %{
    site: site,
    category: category,
    article: article
  } do
    translation_fixture(article, "es")

    kicker = fn path ->
      site_conn(site)
      |> get(path)
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query("article a[href$='/category/electric-vehicles']")
      |> LazyHTML.text()
      |> String.trim()
    end

    # Until there are phrases, it is the category's name.
    assert kicker.(article_path(article)) == "Electric Vehicles"

    {:ok, 1} = RNews.Sites.put_headline_keywords(category, "en", ["Best Electric Cars of {year}"])

    assert kicker.(article_path(article)) ==
             "Best Electric Cars of #{Date.utc_today().year}"

    assert kicker.(article_path(article, "es")) == "Vehículos eléctricos"

    # Each language shows the translation of the article's English phrase.
    {:ok, 3} = RNews.Sites.put_headline_keywords(category, "en", ~w(Zero One Two))
    {:ok, 3} = RNews.Sites.put_headline_keywords(category, "es", ~w(Cero Uno Dos))
    english = Enum.at(~w(Zero One Two), rem(article.id, 3))
    spanish = Enum.at(~w(Cero Uno Dos), rem(article.id, 3))

    assert kicker.(article_path(article)) == english
    assert kicker.(article_path(article, "es")) == spanish
  end

  test "the header is last in the HTML and shown first", %{site: site} do
    html = site_conn(site) |> get("/") |> html_response(200)
    document = LazyHTML.from_document(html)

    header = LazyHTML.query(document, "main ~ footer ~ #site-header.order-first")
    assert Enum.count(header) == 1
    assert Enum.count(LazyHTML.query(header, "#language-menu")) == 1
    assert Enum.count(LazyHTML.query(header, "a[href='/category/electric-vehicles']")) == 1
    assert Enum.count(LazyHTML.query(document, "#language-menu")) == 1
  end

  test "an article with nothing related links to the newest in its category", %{
    site: site,
    category: category,
    article: article
  } do
    article = days_old(article, 2)
    newer = article_fixture(category, %{title: "Something else entirely"})

    html = site_conn(site) |> get(article_path(article)) |> html_response(200)
    assert html =~ "Read also"
    assert html =~ newer.slug
  end

  defp days_old(article, days) do
    article
    |> Ecto.Changeset.change(published_at: DateTime.add(DateTime.utc_now(:second), -days, :day))
    |> RNews.Repo.update!()
  end

  defp link(article, target_id) do
    RNews.Repo.insert!(%RNews.News.ArticleLink{
      article_id: article.id,
      target_id: target_id,
      score: 0.2
    })
  end

  test "an article is at its language, category, headline and date", %{
    site: site,
    category: category,
    article: article
  } do
    article =
      article
      |> Ecto.Changeset.change(published_at: ~U[2026-12-11 23:30:00Z])
      |> RNews.Repo.update!()

    translation_fixture(article, "es")
    path = "/en/electric-vehicles/charging-gets-cheaper/2026-12-11"

    assert article_path(article) == path
    html = site_conn(site) |> get(path) |> html_response(200)
    assert html =~ ~s(rel="canonical" href="http://acme.localhost:4031#{path}")
    assert html =~ ~s(hreflang="es" href="http://acme.localhost:4031/es/electric-vehicles/)

    # The same headline again.
    again = article_fixture(category, %{title: "Charging gets cheaper"})
    assert again.slug =~ ~r/^charging-gets-cheaper-[a-z2-7]{7}$/
  end

  test "an article's other addresses redirect to it", %{site: site, article: article} do
    article
    |> Ecto.Changeset.change(old_slug: "charging-gets-cheaper-abc2345")
    |> RNews.Repo.update!()

    translation_fixture(article, "es")

    for {from, to} <- [
          {"/article/charging-gets-cheaper-abc2345", article_path(article)},
          {"/article/charging-gets-cheaper?utm_source=x",
           article_path(article) <> "?utm_source=x"},
          {"/es/article/charging-gets-cheaper-abc2345", article_path(article, "es")},
          {"/es/wrong/charging-gets-cheaper/2020-01-01", article_path(article, "es")},
          {"/es/electric-vehicles/charging-gets-cheaper", article_path(article, "es")}
        ] do
      assert site_conn(site) |> get(from) |> redirected_to(301) == to
    end

    assert site_conn(site)
           |> get("/en/electric-vehicles/nope/2026-12-11")
           |> redirected_to(301) == "/category/electric-vehicles"
  end

  test "a renamed category's old addresses redirect to its new ones", %{
    site: site,
    category: category,
    article: article
  } do
    old_path = article_path(article)
    {:ok, category} = RNews.Sites.update_category(category, %{name: "EVs", slug: "evs"})
    assert category.old_slugs == ["electric-vehicles"]
    article = RNews.Repo.preload(article, :category, force: true)

    for {from, to} <- [
          {"/category/electric-vehicles", "/category/evs"},
          {"/es/category/electric-vehicles?page=2", "/es/category/evs?page=2"},
          {old_path, article_path(article)}
        ] do
      assert site_conn(site) |> get(from) |> redirected_to(301) == to
    end

    assert site_conn(site) |> get("/category/evs") |> html_response(200) =~ "EVs"

    # A category that takes the old slug has its page back.
    category_fixture(site, %{name: "Electric Vehicles"})
    assert site_conn(site) |> get("/category/electric-vehicles") |> html_response(200)

    # Renaming back drops the slug from the old ones.
    {:ok, category} = RNews.Sites.update_category(category, %{slug: "e-cars"})
    {:ok, category} = RNews.Sites.update_category(category, %{slug: "evs"})
    assert category.old_slugs == ["e-cars", "electric-vehicles"]
  end

  test "an article's headings and lists are shown as such", %{site: site, category: category} do
    article =
      article_fixture(category, %{body: "Intro.\n\n## The plan\n\n- One\n- Two\n\n1. Three"})

    page = site_conn(site) |> get(article_path(article)) |> html_response(200)
    text = LazyHTML.from_document(page)

    assert text |> LazyHTML.query("main article h2") |> LazyHTML.text() == "The plan"

    assert text |> LazyHTML.query("main article ul li") |> Enum.map(&LazyHTML.text/1) == [
             "One",
             "Two"
           ]

    assert text |> LazyHTML.query("main article ol li") |> LazyHTML.text() == "Three"
  end

  describe "tags" do
    alias RNews.News.Tags

    setup %{site: site, category: category, article: article} do
      others =
        for n <- 1..2,
            do: article_fixture(category, %{title: "Battery story #{n}", google_news_id: "b#{n}"})

      for article <- [article | others], do: Tags.put_tags(article, ["Batteries", "Rare"])
      Tags.put_tags(hd(others), ["Batteries"])

      tag = Tags.get_tag(site, "batteries")
      {:ok, tag} = Tags.put_page_keyword(tag, ["How Batteries Work"])
      english = for n <- 1..50, do: "Best Battery Story #{n} of {year}"
      Tags.put_keywords(tag.id, "en", %{name: "Batteries", phrases: english})
      Tags.put_keywords(tag.id, "es", %{name: "Baterías", phrases: ["Mejores baterías"]})
      %{others: others, tag: tag}
    end

    defp topics(site, path) do
      document = site_conn(site) |> get(path) |> html_response(200) |> LazyHTML.from_document()
      links = LazyHTML.query(document, "#topics a")

      Enum.zip(
        LazyHTML.attribute(links, "href"),
        Enum.map(links, &String.trim(LazyHTML.text(&1)))
      )
    end

    test "an article links to its tags' pages with a search phrase", %{
      site: site,
      article: article
    } do
      # "Rare" has too few articles for a page.
      assert [{"/how-batteries-work", text}] = topics(site, article_path(article))
      assert text =~ ~r/^Best Battery Story \d+ of #{Date.utc_today().year}$/
      assert [{"/how-batteries-work", ^text}] = topics(site, article_path(article))

      html = site_conn(site) |> get("/how-batteries-work") |> html_response(200)
      document = LazyHTML.from_document(html)
      assert document |> LazyHTML.query("h1 > a[href='']") |> LazyHTML.text() == "Batteries"
      assert html =~ article_path(article)
      assert html =~ "Battery story 2"
      assert html =~ ~s(rel="canonical" href="http://acme.localhost:4031/how-batteries-work")
      # Not in Spanish yet: the language menu leads to the front page.
      refute html =~ ~s(hreflang="es" href="http://acme.localhost:4031/es/how-batteries-work")
    end

    test "a tag has a page in a language once enough of its articles do", %{
      site: site,
      article: article,
      others: others
    } do
      translation_fixture(article, "es")
      assert topics(site, article_path(article, "es")) == []
      assert site_conn(site) |> get("/es/how-batteries-work") |> redirected_to(302) == "/es"
      refute site_conn(site) |> get("/sitemaps/es.xml") |> response(200) =~ "/how-batteries-work"

      Enum.each(others, &translation_fixture(&1, "es"))

      assert topics(site, article_path(article, "es")) == [
               {"/es/how-batteries-work", "Mejores baterías"}
             ]

      html = site_conn(site) |> get("/es/how-batteries-work") |> html_response(200)
      assert html =~ "Baterías · Acme Gazette"
      assert html =~ ~s(hreflang="en" href="http://acme.localhost:4031/how-batteries-work")

      assert site_conn(site) |> get("/sitemaps/es.xml") |> response(200) =~
               "<loc>http://acme.localhost:4031/es/how-batteries-work</loc>"
    end

    test "a tag that does not exist redirects", %{site: site} do
      assert site_conn(site) |> get("/nothing") |> redirected_to(301) == "/"
      assert site_conn(site) |> get("/es/nothing") |> redirected_to(301) == "/es"
      # Too few articles for a page.
      assert site_conn(site) |> get("/rare") |> redirected_to(302) == "/"
      assert site_conn(site) |> get("/batteries.png") |> response(404)
    end

    test "a tag's page starts with its guide, which has no links", %{
      site: site,
      category: category,
      tag: tag
    } do
      body = "Batteries store energy.\n\n## Inside a cell\n\nThey have <two> ends."

      Tags.put_guide(tag.id, "en", %{
        title: "How Batteries Work: A",
        summary: "In short.",
        body: body
      })

      html = site_conn(site) |> get("/how-batteries-work") |> html_response(200)
      document = LazyHTML.from_document(html)
      text = fn selector -> document |> LazyHTML.query(selector) |> LazyHTML.text() end

      assert text.("h1 > a[href='']") == "How Batteries Work: A"
      assert text.("#guide h2") == "Inside a cell"
      assert text.("#guide p") =~ "They have <two> ends."
      # Only its title's, to the page itself.
      assert document |> LazyHTML.query("#guide a") |> LazyHTML.attribute("href") == [""]
      assert html =~ "<title>How Batteries Work: A · Acme Gazette</title>"
      assert html =~ ~s("@type":"Article")
      assert html =~ "Battery story 2"
      refute html =~ "Every article is written from published reporting."

      # Not again on the next page of stories.
      for n <- 3..21,
          do: category |> article_fixture(%{title: "Cell #{n}"}) |> Tags.put_tags(["Batteries"])

      html = site_conn(site) |> get("/how-batteries-work?page=2") |> html_response(200)
      refute html =~ "Batteries store energy."
    end

    test "a guide written by hand has its page at once, with tables, bold and links", %{
      site: site
    } do
      body = """
      Pick a tool **you trust**, such as [Acme Analytics](https://acme.example/), not [this](javascript:x). Put `<script>` in *every* page, a*b, 3 \\* 4.

      ### What they store

      | Tool | Cookies |
      |---|:---|
      | Acme | **None** |

      - **Fast.** It loads quickly.
      """

      {:ok, tag} =
        Tags.pin(site, %{
          name: "Web Analytics",
          keywords: ["web analytics tools"],
          title: "Web Analytics Tools Compared",
          summary: "Which one to use.",
          body: body
        })

      html = site_conn(site) |> get("/web-analytics-tools") |> html_response(200)
      document = LazyHTML.from_document(html)
      text = fn selector -> document |> LazyHTML.query(selector) |> LazyHTML.text() end

      assert text.("h1 > a[href='']") == "Web Analytics Tools Compared"
      assert html =~ "you trust</strong>, such as"
      assert text.("#guide p a") == "Acme Analytics"

      assert document |> LazyHTML.query("#guide p a") |> LazyHTML.attribute("href") == [
               "https://acme.example/"
             ]

      assert text.("#guide p") =~ "not [this](javascript:x)."
      assert html =~ ">&lt;script&gt;</code> in <em>every</em> page, a*b, 3 * 4."
      assert text.("#guide h2") == "What they store"

      assert document |> LazyHTML.query("#guide th") |> Enum.map(&String.trim(LazyHTML.text(&1))) ==
               ["Tool", "Cookies"]

      assert text.("#guide td strong") == "None"
      assert text.("#guide li strong") == "Fast."
      assert site_conn(site) |> get("/sitemaps/en.xml") |> response(200) =~ "/web-analytics-tools"

      # In Spanish once it is translated.
      Tags.put_keywords(tag.id, "es", %{name: "Analítica web", phrases: []})
      assert site_conn(site) |> get("/es/web-analytics-tools") |> redirected_to(302) == "/es"
      Tags.put_guide(tag.id, "es", %{title: "Herramientas", summary: "Cuál.", body: "Elige."})

      assert site_conn(site) |> get("/es/web-analytics-tools") |> html_response(200) =~
               "Herramientas"
    end

    test "an article's text links to guides once it is a day old", %{
      site: site,
      category: category,
      tag: tag
    } do
      guide = %{title: "How Batteries Work: A", summary: "S", body: "Text."}
      Tags.put_guide(tag.id, "en", guide)
      now = DateTime.utc_now(:second)

      [old, new] =
        for {days, id} <- [{-2, "old"}, {0, "new"}] do
          article_fixture(category, %{
            title: "A #{id} story",
            body: "They sell cheap batteries in Ohio.",
            published_at: DateTime.add(now, days, :day),
            google_news_id: id
          })
        end

      link = ~s(href="/how-batteries-work" title="How Batteries Work: A")
      assert site_conn(site) |> get(article_path(old)) |> html_response(200) =~ link
      refute site_conn(site) |> get(article_path(new)) |> html_response(200) =~ link
    end

    test "a tag's other addresses redirect to it", %{
      site: site,
      article: article,
      others: others
    } do
      Enum.each([article | others], &translation_fixture(&1, "es"))

      for {from, to} <- [
            {"/batteries", "/how-batteries-work"},
            {"/tag/batteries", "/how-batteries-work"},
            {"/tag/batteries?page=2", "/how-batteries-work?page=2"},
            {"/en/how-batteries-work", "/how-batteries-work"},
            {"/es/tag/batteries", "/es/how-batteries-work"}
          ],
          do: assert(site_conn(site) |> get(from) |> redirected_to(301) == to)

      # Not in French, which the site does not publish.
      assert site_conn(site) |> get("/fr/batteries") |> redirected_to(301) == "/"
    end

    test "a tag named like a language leaves it its front page", %{site: site, article: article} do
      Tags.put_tags(article, ["ES"])
      assert Tags.get_tag(site, "es-news")
      assert site_conn(site) |> get("/es") |> html_response(200) =~ ~s(lang="es")
    end
  end

  test "robots.txt names the site's sitemap", %{site: site} do
    assert site_conn(site) |> get("/robots.txt") |> response(200) ==
             "User-agent: *\nAllow: /\n\nSitemap: http://acme.localhost:4031/sitemap.xml\n" <>
               "Sitemap: http://acme.localhost:4031/sitemaps/news.xml\n"

    # The dashboard's has none.
    assert build_conn() |> get("/robots.txt") |> response(200) == "User-agent: *\nAllow: /\n"
  end

  test "there is a sitemap for every language", %{site: site, article: article} do
    xml = site_conn(site) |> get("/sitemap.xml") |> response(200)

    for locale <- ~w(en es ja),
        do: assert(xml =~ "<loc>http://acme.localhost:4031/sitemaps/#{locale}.xml</loc>")

    xml = site_conn(site) |> get("/sitemaps/en.xml") |> response(200)
    assert xml =~ "<loc>http://acme.localhost:4031#{article_path(article)}</loc>"
    assert xml =~ "<loc>http://acme.localhost:4031/category/electric-vehicles</loc>"
    refute xml =~ "/es/"

    xml = site_conn(site) |> get("/sitemaps/ja.xml") |> response(200)
    assert xml =~ "<loc>http://acme.localhost:4031/ja</loc>"
    # Not until it is translated, with the time of its translation.
    refute xml =~ article.slug

    article
    |> translation_fixture("ja")
    |> Ecto.Changeset.change(updated_at: ~U[2027-01-02 03:04:05Z])
    |> RNews.Repo.update!()

    xml = site_conn(site) |> get("/sitemaps/ja.xml") |> response(200)

    assert xml =~
             "<loc>http://acme.localhost:4031#{article_path(article, "ja")}</loc>" <>
               "<lastmod>2027-01-02T03:04:05Z</lastmod>"

    # The site is not published in French.
    assert site_conn(site) |> get("/sitemaps/fr.xml") |> response(404)
  end

  test "an Italian edition has Italian interface text and translations", %{
    site: site,
    article: article
  } do
    site
    |> Ecto.Changeset.change(translation_locales: ["it"])
    |> RNews.Repo.update!()

    {:ok, _} =
      RNews.News.put_translation(article, "it", %{
        title: "Titolo italiano",
        summary: "Riassunto.",
        body: "Primo paragrafo."
      })

    html = site_conn(site) |> get(article_path(article, "it")) |> html_response(200)
    document = LazyHTML.from_document(html)

    assert LazyHTML.attribute(LazyHTML.query(document, "html"), "lang") == ["it"]
    assert html =~ "Titolo italiano"
    assert html =~ "Primo paragrafo."
    assert html =~ "Ogni articolo è scritto a partire da notizie già pubblicate."
    assert powered_by_text(html) =~ "Realizzato con:"
  end

  test "Arabic, Hebrew and Persian editions read right to left", %{site: site, article: article} do
    site
    |> Ecto.Changeset.change(translation_locales: ["ar", "fa", "he", "es"])
    |> RNews.Repo.update!()

    {:ok, _} =
      RNews.News.put_translation(article, "ar", %{title: "عنوان", summary: "ملخص", body: "نص"})

    dir = fn path, selector ->
      site_conn(site)
      |> get(path)
      |> html_response(200)
      |> LazyHTML.from_document()
      |> LazyHTML.query(selector)
      |> LazyHTML.attribute("dir")
    end

    assert dir.("/ar", "html") == ["rtl"]
    assert dir.("/fa", "html") == ["rtl"]
    assert dir.("/he", "html") == ["rtl"]
    assert dir.("/es", "html") == ["ltr"]
    assert dir.("/", "html") == ["ltr"]

    assert dir.(article_path(article, "ar"), "main > article") == ["rtl"]
  end

  test "every language has its own interface text", %{site: site} do
    site
    |> Ecto.Changeset.change(translation_locales: RNews.Locales.translations())
    |> RNews.Repo.update!()

    for locale <- RNews.Locales.translations() do
      html = site_conn(site) |> get("/#{locale}") |> html_response(200)
      document = LazyHTML.from_document(html)

      refute powered_by_text(html) =~ "Powered by:", locale

      assert Enum.count(LazyHTML.query(document, "#language-menu a")) ==
               length(RNews.Locales.all())
    end
  end

  test "a language browsers have no dates in brings the names of its own", %{site: site} do
    site
    |> Ecto.Changeset.change(translation_locales: RNews.Locales.translations())
    |> RNews.Repo.update!()

    for locale <- RNews.Locales.translations() do
      html = site_conn(site) |> get("/#{locale}") |> html_response(200)
      body = html |> LazyHTML.from_document() |> LazyHTML.query("body")

      names =
        for name <- ["data-months", "data-weekdays"],
            names <- LazyHTML.attribute(body, name),
            do: names |> String.split("|") |> Enum.uniq() |> length()

      assert names == if(locale in ~w(ha zu yo ig tw), do: [12, 7], else: []), locale
    end
  end

  test "a verified custom domain becomes the canonical URL", %{site: site} do
    site
    |> Ecto.Changeset.change(domain_verified_at: DateTime.utc_now(:second))
    |> RNews.Repo.update!()

    html = site_conn(site) |> get("/") |> html_response(200)
    assert html =~ ~s(rel="canonical" href="http://news.acme.com:4031/")
  end

  describe "analytics" do
    test "is on every page of a site with an ID", %{site: site, article: article} do
      site
      |> Ecto.Changeset.change(ga4_id: "G-TEST123456", ssa_id: "acct_test123456")
      |> RNews.Repo.update!()

      for path <- ["/", "/es", article_path(article)] do
        document = site_conn(site) |> get(path) |> html_response(200) |> LazyHTML.from_document()

        tag = LazyHTML.query(document, "script[src*='googletagmanager.com']")

        assert LazyHTML.attribute(tag, "src") ==
                 ["https://www.googletagmanager.com/gtag/js?id=G-TEST123456"]

        own = LazyHTML.query(document, "script[src='/assets/js/site.js']")
        assert LazyHTML.attribute(own, "data-ga4") == ["G-TEST123456"]

        ssa = LazyHTML.query(document, "script[src='https://seriouslysimpleanalytics.com/wa.js']")
        assert LazyHTML.attribute(ssa, "data-site") == ["acct_test123456"]
      end
    end

    test "is left out for sites without an ID", %{site: site} do
      html = site_conn(site) |> get("/") |> html_response(200)
      refute html =~ "googletagmanager"
      refute html =~ "seriouslysimpleanalytics"
      refute html =~ "site.js"
    end
  end

  describe "Google AdSense" do
    test "stays off pages in a language AdSense does not support", %{site: site} do
      site
      |> Ecto.Changeset.change(
        adsense_client: "ca-pub-3179395830180221",
        translation_locales: ["ar", "fa", "la"]
      )
      |> RNews.Repo.update!()

      scripts = fn path ->
        site_conn(site) |> get(path) |> html_response(200) |> adsense_scripts() |> Enum.count()
      end

      assert scripts.("/ar") == 1
      assert scripts.("/fa") == 0
      assert scripts.("/la") == 0
    end

    test "loads with the site's publisher ID on every indexable page", %{
      site: site,
      article: article
    } do
      site
      |> Ecto.Changeset.change(adsense_client: "ca-pub-3179395830180221")
      |> RNews.Repo.update!()

      for path <- ["/", "/es", "/category/electric-vehicles", article_path(article)] do
        script = adsense_scripts(site_conn(site) |> get(path) |> html_response(200))
        assert Enum.count(script) == 1, path

        assert LazyHTML.attribute(script, "src") == [
                 "https://pagead2.googlesyndication.com/pagead/js/adsbygoogle.js?client=ca-pub-3179395830180221"
               ],
               path

        assert LazyHTML.attribute(script, "crossorigin") == ["anonymous"]
        assert LazyHTML.attribute(script, "async") == [""]
      end

      assert adsense_scripts(site_conn(site) |> get("/no-such-file.png") |> html_response(404))
             |> Enum.empty?()
    end

    test "is left out of languages Google does not allow ads in", %{site: site} do
      site
      |> Ecto.Changeset.change(
        adsense_client: "ca-pub-3179395830180221",
        translation_locales: ["es", "la", "sw"]
      )
      |> RNews.Repo.update!()

      with_ads =
        for path <- ["/", "/es", "/la", "/sw"],
            html = site_conn(site) |> get(path) |> html_response(200),
            not Enum.empty?(adsense_scripts(html)),
            do: path

      assert with_ads == ["/", "/es"]
    end

    test "is left out for sites without a publisher ID", %{site: site} do
      assert adsense_scripts(site_conn(site) |> get("/") |> html_response(200)) |> Enum.empty?()
    end

    defp adsense_scripts(html) do
      html
      |> LazyHTML.from_document()
      |> LazyHTML.query(~s(head script[src^="https://pagead2.googlesyndication.com/"]))
    end
  end

  describe "the Powered by footer link" do
    alias RNewsWeb.Site.PoweredBy

    test "links to RNews with the page's own keyword", %{site: site, article: article} do
      for path <- ["/", "/category/electric-vehicles", article_path(article), "/es"] do
        link = powered_by_link(site_conn(site) |> get(path) |> html_response(200))

        assert LazyHTML.attribute(link, "href") == [RNewsWeb.Endpoint.url() <> "/"], path
        assert LazyHTML.text(link) |> String.trim() == PoweredBy.anchor_text(site, path), path
      end
    end

    test "keeps its keyword across reloads, pages of a list and domain verification", %{
      site: site,
      category: category
    } do
      for _ <- 1..20, do: article_fixture(category)
      anchor = fn path -> site_conn(site) |> get(path) |> html_response(200) |> anchor() end
      first = anchor.("/category/electric-vehicles")

      assert anchor.("/category/electric-vehicles") == first
      assert anchor.("/category/electric-vehicles?page=2") == first

      site
      |> Ecto.Changeset.change(domain_verified_at: DateTime.utc_now(:second))
      |> RNews.Repo.update!()

      assert anchor.("/category/electric-vehicles") == first
    end

    test "is labelled in the page's language", %{site: site} do
      assert site_conn(site) |> get("/es") |> html_response(200) |> powered_by_text() =~
               "Con tecnología de:"

      assert site_conn(site) |> get("/") |> html_response(200) |> powered_by_text() =~
               "Powered by:"
    end

    test "is on our own news site too", %{site: site} do
      # At its own domain, because tests serve the dashboard at www.localhost.
      site
      |> Ecto.Changeset.change(
        slug: "www",
        custom_domain: "news.example.com",
        domain_verified_at: DateTime.utc_now(:second)
      )
      |> RNews.Repo.update!()

      for path <- ["/", "/category/electric-vehicles"] do
        conn = Map.put(build_conn(), :host, "news.example.com")
        link = conn |> get(path) |> html_response(200) |> powered_by_link()

        assert LazyHTML.attribute(link, "href") == [RNewsWeb.Endpoint.url() <> "/"], path
        assert LazyHTML.text(link) |> String.trim() == PoweredBy.anchor_text(site, path), path
      end
    end

    defp powered_by_link(html),
      do: html |> LazyHTML.from_document() |> LazyHTML.query("#powered-by a")

    defp anchor(html), do: html |> powered_by_link() |> LazyHTML.text() |> String.trim()

    defp powered_by_text(html),
      do: html |> LazyHTML.from_document() |> LazyHTML.query("#powered-by") |> LazyHTML.text()
  end

  test "the dashboard host is not a news site" do
    assert build_conn() |> get("/") |> html_response(200) =~ "A news site that writes itself"
  end

  defp article_path(article, locale \\ "en"),
    do: RNewsWeb.Site.Paths.article_path(locale, RNews.Repo.preload(article, :category))
end
