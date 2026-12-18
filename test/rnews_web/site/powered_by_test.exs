defmodule RNewsWeb.Site.PoweredByTest do
  use ExUnit.Case, async: true

  alias RNewsWeb.Site.PoweredBy

  @site %{id: 42}
  @paths for n <- 1..300, do: "/article/story-#{n}"

  test "a page always gets the same keyword from the list" do
    anchor = PoweredBy.anchor_text(@site, "/article/charging-gets-cheaper")

    assert anchor in PoweredBy.keywords()
    assert PoweredBy.anchor_text(@site, "/article/charging-gets-cheaper") == anchor
  end

  test "trailing slashes, query strings and fragments are the same page" do
    assert PoweredBy.anchor_text(@site, "/es/") == PoweredBy.anchor_text(@site, "/es")
    assert PoweredBy.anchor_text(@site, "") == PoweredBy.anchor_text(@site, "/")

    assert PoweredBy.anchor_text(@site, "/category/ev?page=2#top") ==
             PoweredBy.anchor_text(@site, "/category/ev")
  end

  test "keywords vary across a site's pages and across sites" do
    anchors = Enum.map(@paths, &PoweredBy.anchor_text(@site, &1))
    assert anchors |> Enum.uniq() |> length() >= 200

    same_path = for id <- 1..200, do: PoweredBy.anchor_text(%{id: id}, "/bitcoin")
    assert same_path |> Enum.uniq() |> length() >= 150
  end

  test "every site's home page has the same text in all languages" do
    for path <- ["/", "/es", "/fr/", "/?page=2"], site <- [@site, %{id: 3, slug: "www"}] do
      assert PoweredBy.anchor_text(site, path) == "AI News Article Generator", path
    end

    # A tag's page is not a home page.
    assert PoweredBy.anchor_text(@site, "/bitcoin") in PoweredBy.keywords()
  end

  test "each section of our own sites has its own topical keyword in all languages" do
    sections = %{
      "www" => ~w(ai business compliance cosmic crypto entertainment health international science
           sports technology usa),
      "csuitenecessities" => ~w(ceos cros ctos cfos-coos),
      "seriouslysimpleanalytics" =>
        ~w(google-analytics alternatives ai-crawlers ai-agents data-stack)
    }

    anchors =
      for {site_slug, slugs} <- sections, slug <- slugs do
        site = %{id: 1, slug: site_slug}
        anchor = PoweredBy.anchor_text(site, "/category/#{slug}")

        assert PoweredBy.anchor_text(site, "/es/category/#{slug}") == anchor
        assert PoweredBy.anchor_text(%{site | id: 2}, "/category/#{slug}?page=2") == anchor
        assert length(String.split(anchor)) in 3..5, anchor
        assert anchor =~ ~r/^AI (.+ )?news generator$/, anchor
        anchor
      end

    assert length(anchors) == 21
    assert anchors == Enum.uniq(anchors)

    assert PoweredBy.anchor_text(%{id: 3, slug: "www"}, "/category/crypto") ==
             "AI crypto news generator"
  end

  test "other sections take theirs from the list" do
    assert PoweredBy.anchor_text(@site, "/category/ev") in PoweredBy.keywords()
    assert PoweredBy.anchor_text(@site, "/category/alternatives") in PoweredBy.keywords()
  end

  test "the list has 566 keywords of three to five words, with no duplicates" do
    keywords = PoweredBy.keywords()
    assert length(keywords) == 566
    assert keywords == Enum.uniq_by(keywords, &String.downcase/1)

    for keyword <- keywords do
      assert length(String.split(keyword)) in 3..5, keyword
      assert keyword == String.trim(keyword), keyword
      refute keyword =~ ~r/seo/i, keyword
    end
  end
end
