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
    assert anchors |> Enum.uniq() |> length() >= 40

    homes = for id <- 1..200, do: PoweredBy.anchor_text(%{id: id}, "/")
    assert homes |> Enum.uniq() |> length() >= 40
  end

  test "the list has no duplicates" do
    keywords = PoweredBy.keywords()
    assert length(keywords) == 50
    assert keywords == Enum.uniq_by(keywords, &String.downcase/1)
  end
end
