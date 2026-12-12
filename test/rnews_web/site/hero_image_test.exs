defmodule RNewsWeb.Site.HeroImageTest do
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures

  alias RNews.News.Tags
  alias RNewsWeb.Site.{HeroImage, Paths}

  test "the address picks one of the category's images, always the same one" do
    paths = for n <- 1..200, do: "/en/crypto/story-#{n}/2026-12-11"
    images = Enum.map(paths, &HeroImage.for_path(%{slug: "crypto"}, &1).large)

    assert images == Enum.map(paths, &HeroImage.for_path(%{slug: "crypto"}, &1).large)

    assert images |> Enum.uniq() |> Enum.sort() ==
             for(n <- 1..5, do: "/images/heroes/crypto-#{n}-1600.webp")
  end

  test "a category without images has none" do
    assert HeroImage.for_path(%{slug: "ceos"}, "/en/ceos/story/2026-12-11") == nil
  end

  test "every image is there in every size" do
    files = :rnews |> Application.app_dir("priv/static/images/heroes") |> File.ls!()

    expected =
      for name <- HeroImage.names(),
          type <- ["-1600.webp", "-800.webp", "-1200.jpg"],
          do: name <> type

    assert length(expected) == 180
    assert expected -- files == []
  end

  # The page, shared links and search engines have this image.
  defp assert_hero(site, path, hero) do
    html = site_conn(site) |> get(path) |> html_response(200)
    document = LazyHTML.from_document(html)
    image = LazyHTML.query(document, "article img#hero")
    share = "http://acme.localhost:4031" <> hero.share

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

      hero = HeroImage.for_path(category, Paths.article_path("en", article))

      for locale <- ["en" | @translations] do
        path = Paths.article_path(locale, article)
        assert_hero(site, path, hero)
      end
    end

    test "a guide has an image of its tag's category, the same in every language", %{site: site} do
      category = category_fixture(site, %{name: "Crypto"})
      tag = tag_with_guides(site, category)
      hero = HeroImage.for_path(category, Paths.tag_path("en", tag.slug))

      for locale <- ["en" | @translations],
          do: assert_hero(site, Paths.tag_path(locale, tag.slug), hero)

      # The next page of stories has no guide, so no image either.
      html = site_conn(site) |> get("/how-bitcoin-works?page=2") |> html_response(200)
      refute html =~ ~s(id="hero")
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
