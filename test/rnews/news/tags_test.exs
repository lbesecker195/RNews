defmodule RNews.News.TagsTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures

  alias RNews.News.{Article, Phrase, Tag, Tags, TagWriter}

  setup do
    site = site_fixture(user_scope_fixture(), %{translation_locales: ["es", "ja"]})
    category = category_fixture(site, %{name: "Crypto"})
    %{site: site, category: category}
  end

  defp names(article, locale \\ "en"),
    do: for(tag <- Tags.list_for_article(article, locale), do: tag.name)

  test "an article reuses the site's tags", %{site: site, category: category} do
    [one, two] = [article_fixture(category), article_fixture(category)]

    Tags.put_tags(one, ["Bitcoin", "Interest Rates", "U.S. Economy"])
    Tags.put_tags(two, ["bitcoin", "Interest Rate", "US Economy", "Ethereum", "Ethereum"])

    assert Tags.list_names(site.id, 10) ==
             [{"Bitcoin", 2}, {"Interest Rates", 2}, {"U.S. Economy", 2}, {"Ethereum", 1}]

    assert Repo.all(from t in Tag, order_by: t.id, select: t.slug) ==
             ["bitcoin", "interest-rates", "us-economy", "ethereum"]
  end

  test "tagging an article does not make it look changed", %{site: site, category: category} do
    [one, two] = [article_fixture(category), article_fixture(category)]
    Tags.put_tags(one, ["Bitcoin"])
    assert [%Article{id: id}] = Tags.list_untagged(site.id, 10)
    assert id == two.id
    assert Repo.reload!(one).updated_at == one.updated_at

    # Nothing fits this one, which is not asked about again.
    Tags.put_tags(two, [])
    assert Tags.list_untagged(site.id, 10) == []
  end

  test "a tag gets its page with its third article, in each language", %{
    site: site,
    category: category
  } do
    [first | _] = articles = for _ <- 1..3, do: article_fixture(category)
    articles |> Enum.take(2) |> Enum.each(&Tags.put_tags(&1, ["Bitcoin"]))
    assert Tags.list_without_keywords(10) == []

    Tags.put_tags(List.last(articles), ["Bitcoin", "Ethereum"])
    assert [{tag, "en"}, {tag, "es"}, {tag, "ja"}] = Tags.list_without_keywords(10)
    assert tag.name == "Bitcoin"
    assert length(Tags.headlines([tag.id])[tag.id]) == 3

    for locale <- ["en", "es"],
        do: Tags.put_keywords(tag.id, locale, %{name: "Bitcoin #{locale}", phrases: ["A", "B"]})

    assert [{_tag, "ja"}] = Tags.list_without_keywords(10)
    assert names(first) == ["Bitcoin en"]
    assert [%{slug: "bitcoin"}] = Tags.list_for_sitemap(site, "en")

    # Two of its articles are in Spanish, then all three.
    articles |> Enum.take(2) |> Enum.each(&translation_fixture(&1, "es"))
    assert names(first, "es") == []
    assert Tags.list_for_sitemap(site, "es") == []
    assert Tags.names(tag) == %{"en" => "Bitcoin en"}

    articles |> List.last() |> translation_fixture("es")
    assert names(first, "es") == ["Bitcoin es"]
    assert Tags.names(tag) == %{"en" => "Bitcoin en", "es" => "Bitcoin es"}
  end

  test "links to a tag spread over its phrases, and a page keeps its own" do
    tag = %{slug: "bitcoin", name: "Bitcoin", phrases: for(n <- 1..50, do: "Bitcoin #{n}")}
    paths = for n <- 1..1_000, do: "/en/crypto/story-#{n}/2026-12-11"
    used = paths |> Enum.map(&Tags.link_text(tag, &1)) |> Enum.frequencies()

    assert map_size(used) == 50
    assert Enum.max(Map.values(used)) < 45
    assert Enum.map(paths, &Tags.link_text(tag, &1)) == Enum.map(paths, &Tags.link_text(tag, &1))

    # Two tags on one page do not move together.
    other = %{tag | slug: "ethereum"}
    assert Enum.any?(paths, &(Tags.link_text(tag, &1) != Tags.link_text(other, &1)))

    year = Integer.to_string(Date.utc_today().year)
    assert Tags.link_text(%{tag | phrases: ["Bitcoin in {year}"]}, "/") == "Bitcoin in " <> year
    assert Tags.link_text(%{tag | phrases: []}, "/") == "Bitcoin"
  end

  test "phrases about a past year, repeats and unusable ones are left out" do
    good = for n <- 1..60, do: "#{n}. Bitcoin Question #{n} for {year}"
    bad = ["NATO Treaty of 1949", "The 2024 Halving", "{year}", "", String.duplicate("a", 90)]

    assert {:ok, %{name: "Bitcoin", phrases: phrases}} =
             TagWriter.read_keywords(%{
               "name" => " Bitcoin ",
               "phrases" => bad ++ ["BITCOIN question 1 for {year}" | good]
             })

    assert length(phrases) == 50

    assert Enum.take(phrases, 2) == [
             "BITCOIN question 1 for {year}",
             "Bitcoin Question 2 for {year}"
           ]

    assert {:error, _} =
             TagWriter.read_keywords(%{"name" => "X", "phrases" => Enum.take(good, 5)})

    assert Phrase.clean("Best of 2026") == "Best of {year}"
  end
end
