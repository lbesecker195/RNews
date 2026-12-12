defmodule RNewsWeb.Site.HeroImageTest do
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures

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

  describe "on an article's page" do
    @translations ["es", "fr", "de", "ja", "ar"]

    setup do
      site =
        site_fixture(user_scope_fixture(), %{slug: "acme", translation_locales: @translations})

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
    end

    test "nothing changes in a category without images", %{site: site} do
      category = category_fixture(site, %{name: "Electric Vehicles"})
      article = %{article_fixture(category) | category: category}
      html = site_conn(site) |> get(Paths.article_path("en", article)) |> html_response(200)

      refute html =~ ~s(id="hero")
      refute html =~ ~s("image")
      refute html =~ "og:image"
    end
  end
end
