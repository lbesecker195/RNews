defmodule RNewsWeb.Site.HeroImageTest do
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures

  alias RNews.News.Tags
  alias RNewsWeb.Site.{HeroImage, Paths}

  @site %{slug: "acme"}

  test "the address picks one of the category's images, always the same one" do
    paths = for n <- 1..200, do: "/en/crypto/story-#{n}/2026-12-11"
    images = Enum.map(paths, &HeroImage.for_path(@site, %{slug: "crypto"}, &1).large)

    assert images == Enum.map(paths, &HeroImage.for_path(@site, %{slug: "crypto"}, &1).large)

    assert images |> Enum.uniq() |> Enum.sort() ==
             Enum.sort(for n <- 1..10, do: "/images/heroes/crypto-#{n}-1600.webp")
  end

  test "a site with images of its own has ten for each of its categories" do
    site = %{slug: "csuitenecessities"}
    paths = for n <- 1..300, do: "/ceos/story-#{n}/2026-12-15"
    images = Enum.map(paths, &HeroImage.for_path(site, %{slug: "ceos"}, &1))

    assert images |> Enum.map(& &1.large) |> Enum.uniq() |> Enum.sort() ==
             Enum.sort(for n <- 1..10, do: "/images/heroes/csuitenecessities/ceos-#{n}-1600.webp")

    assert hd(images).small =~ ~r"^/images/heroes/csuitenecessities/ceos-\d+-800\.webp$"
    assert hd(images).share =~ ~r"^/images/heroes/csuitenecessities/ceos-\d+-1200\.jpg$"

    # They are that site's own: another site's CEOs get none.
    assert HeroImage.for_path(@site, %{slug: "ceos"}, hd(paths)) == nil
  end

  test "on such a site, a guide without stories yet gets any of the site's images" do
    site = %{slug: "seriouslysimpleanalytics"}
    paths = for n <- 1..400, do: "/guide-#{n}"
    images = paths |> Enum.map(&HeroImage.for_path(site, nil, &1).large) |> Enum.uniq()

    assert images == Enum.uniq(Enum.map(paths, &HeroImage.for_path(site, nil, &1).large))

    assert Enum.all?(
             images,
             &(&1 =~ ~r"^/images/heroes/seriouslysimpleanalytics/[a-z-]+-\d+-1600\.webp$")
           )

    # From more than one of its categories.
    assert images |> Enum.map(&Regex.replace(~r"-\d+-1600.*", &1, "")) |> Enum.uniq() |> length() >
             1
  end

  test "a category without images has none" do
    assert HeroImage.for_path(@site, %{slug: "ceos"}, "/en/ceos/story/2026-12-11") == nil

    assert HeroImage.for_path(
             %{slug: "seriouslysimpleanalytics"},
             %{slug: "seo"},
             "/seo/a/2026-12-15"
           ) == nil

    assert HeroImage.for_path(@site, nil, "/bitcoin") == nil
  end

  test "every image is there in every size" do
    dir = Application.app_dir(:rnews, "priv/static/images/heroes")

    expected =
      for name <- HeroImage.names(),
          type <- ["-1600.webp", "-800.webp", "-1200.jpg"],
          do: name <> type

    # 120 shared, and 90 of two sites' own.
    assert length(expected) == 630
    assert Enum.reject(expected, &File.regular?(Path.join(dir, &1))) == []
  end

  # The page, shared links and search engines have this image.
  defp assert_hero(site, path, hero) do
    html = site_conn(site) |> get(path) |> html_response(200)
    document = LazyHTML.from_document(html)
    image = LazyHTML.query(document, "article img#hero")
    share = "http://#{site.slug}.localhost:4031" <> hero.share

    assert LazyHTML.attribute(image, "src") == [hero.large]
    assert LazyHTML.attribute(image, "srcset") == ["#{hero.small} 800w, #{hero.large} 1600w"]

    assert document
           |> LazyHTML.query("meta[property='og:image']")
           |> LazyHTML.attribute("content") == [share]

    assert html =~ ~s("image":[#{Jason.encode!(share, escape: :html_safe)}])
  end

  describe "on the site" do
    @translations ["es", "fr", "de", "ja", "ar"]

    setup do
      site =
        user_scope_fixture()
        |> enterprise_user()
        |> site_fixture(%{slug: "acme", translation_locales: @translations})

      %{site: site}
    end

    test "the same image shows in every language, and shared links and search engines get it", %{
      site: site
    } do
      category = category_fixture(site, %{name: "Crypto"})
      article = %{article_fixture(category) | category: category}
      for locale <- @translations, do: translation_fixture(article, locale)

      hero = HeroImage.for_path(site, category, Paths.article_path("en", article))

      for locale <- ["en" | @translations] do
        path = Paths.article_path(locale, article)
        assert_hero(site, path, hero)
      end
    end

    test "a guide has an image of its tag's category, the same in every language", %{site: site} do
      category = category_fixture(site, %{name: "Crypto"})
      tag = tag_with_guides(site, category)
      hero = HeroImage.for_path(site, category, Paths.tag_path("en", tag.slug))

      for locale <- ["en" | @translations],
          do: assert_hero(site, Paths.tag_path(locale, tag.slug), hero)

      # The next page of stories has no guide, so no image either.
      for n <- 4..21,
          do: category |> article_fixture(%{title: "Coin #{n}"}) |> Tags.put_tags(["Bitcoin"])

      html = site_conn(site) |> get("/how-bitcoin-works?page=2") |> html_response(200)
      refute html =~ ~s(id="hero")
    end

    test "a site with images of its own shows them" do
      site =
        user_scope_fixture()
        |> enterprise_user()
        |> site_fixture(%{slug: "seriouslysimpleanalytics"})

      category = category_fixture(site, %{name: "Data Stack"})
      article = %{article_fixture(category) | category: category}
      hero = HeroImage.for_path(site, category, Paths.article_path("en", article))

      assert hero.large =~ "/images/heroes/seriouslysimpleanalytics/data-stack-"
      assert_hero(site, Paths.article_path("en", article), hero)
    end

    test "nothing changes in a category without images", %{site: site} do
      category = category_fixture(site, %{name: "Electric Vehicles"})
      article = %{article_fixture(category) | category: category}
      html = site_conn(site) |> get(Paths.article_path("en", article)) |> html_response(200)

      refute html =~ ~s(id="hero")
      refute html =~ ~s("image")
      refute html =~ "og:image"

      tag = tag_with_guides(site, category)
      html = site_conn(site) |> get(Paths.tag_path("en", tag.slug)) |> html_response(200)
      assert html =~ ~s(id="guide")
      refute html =~ ~s(id="hero")
      refute html =~ ~s("image")
    end

    defp tag_with_guides(site, category) do
      for n <- 1..3 do
        article = article_fixture(category, %{title: "Coin #{n}", google_news_id: "coin#{n}"})
        Tags.put_tags(article, ["Bitcoin"])
        for locale <- @translations, do: translation_fixture(article, locale)
      end

      {:ok, tag} = site |> Tags.get_tag("bitcoin") |> Tags.put_page_keyword(["How Bitcoin Works"])

      for locale <- ["en" | @translations] do
        Tags.put_keywords(tag.id, locale, %{name: "Bitcoin", phrases: []})
        Tags.put_guide(tag.id, locale, %{title: "Guide", summary: "S", body: "Text."})
      end

      tag
    end
  end
end
