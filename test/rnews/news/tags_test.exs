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

  test "a tag's main category is the one most of its articles are in", %{
    site: site,
    category: crypto
  } do
    health = category_fixture(site, %{name: "Health"})
    [first | rest] = for c <- [crypto, health, health], do: article_fixture(c)

    Tags.put_tags(first, ["Bitcoin"])
    tag = Tags.get_tag(site, "bitcoin")
    assert Tags.main_category(tag).id == crypto.id

    Enum.each(rest, &Tags.put_tags(&1, ["Bitcoin"]))
    assert Tags.main_category(tag).id == health.id

    Enum.each([first | rest], &Tags.put_tags(&1, []))
    assert Tags.main_category(tag) == nil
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

  test "a guide written by hand needs no articles, and is translated", %{site: site} do
    guide = %{title: "T", summary: "S", body: "B"}
    keywords = ["web analytics tools", "GA4 alternative for developers"]
    {:ok, tag} = Tags.pin(site, Map.merge(guide, %{name: "Web Analytics", keywords: keywords}))

    assert %Tag{pinned: true, slug: "web-analytics-tools"} = tag
    assert Tags.names(tag) == %{"en" => "Web Analytics"}

    assert Repo.get_by!(RNews.News.TagKeywords, tag_id: tag.id, locale: "en").phrases ==
             ["Web Analytics Tools", "GA4 Alternative for Developers"]

    # Its names in the site's other languages, then its guide in each.
    assert for({t, locale} <- Tags.list_without_keywords(10), t.id == tag.id, do: locale) ==
             ["es", "ja"]

    assert Tags.list_without_guide(10) == []
    Tags.put_keywords(tag.id, "es", %{name: "Analítica web", phrases: []})
    assert [{%Tag{id: id}, "es", _written}] = Tags.list_without_guide(10)
    assert id == tag.id
    assert Tags.names(tag) == %{"en" => "Web Analytics"}

    Tags.put_guide(tag.id, "es", guide)
    assert Tags.list_without_guide(10) == []
    assert Tags.names(tag) == %{"en" => "Web Analytics", "es" => "Analítica web"}

    # A new text replaces it, and is translated again.
    {:ok, again} =
      Tags.pin(
        site,
        %{guide | title: "T2"} |> Map.merge(%{name: "web analytics", keywords: keywords})
      )

    assert again.id == tag.id and again.slug == "web-analytics-tools"
    assert Tags.get_guide(tag.id, "en").title == "T2"
    assert Tags.get_guide(tag.id, "es") == nil
    assert [{%Tag{id: ^id}, "es", _written}] = Tags.list_without_guide(10)
  end

  test "lists and removes the guides written by hand", %{site: site} do
    guide = %{
      title: "T",
      summary: "S",
      body: "B",
      name: "Web Analytics",
      keywords: ["web analytics"]
    }

    {:ok, tag} = Tags.pin(site, guide)
    Tags.put_guide(tag.id, "es", %{title: "T", summary: "S", body: "B"})

    assert [%{tag: %Tag{id: id}, guide: %{title: "T"}, translated: ["es"]}] =
             Tags.list_pinned(site)

    assert id == tag.id
    assert %{guide: %{body: "B"}, phrases: ["Web Analytics"]} = Tags.get_pinned!(site, tag.id)

    # The same text again keeps its translations.
    {:ok, _} = Tags.pin(site, guide)
    assert Tags.get_guide(tag.id, "es")

    assert Tags.address(site.id, "Web Analytics") == nil
    assert Tags.address(site.id, "Web Analytics", tag.id) == "/web-analytics"
    assert Tags.address(site.id, "Other Topic") == "/other-topic"
    assert Tags.address(site.id, "api") == nil

    {:ok, _} = Tags.unpin(tag)
    assert Tags.list_pinned(site) == []
    assert Tags.get_guide(tag.id, "en") == nil and Tags.get_guide(tag.id, "es") == nil
    assert Tags.list_without_guide(10) == []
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

    # Not before its address is settled.
    assert names(first) == []
    assert Tags.list_for_sitemap(site, "en") == []
    assert [%{name: "Bitcoin"}] = Tags.list_without_page_keyword(10)
    {:ok, tag} = Tags.put_page_keyword(tag, ["How Bitcoin Works"])
    assert Tags.list_without_page_keyword(10) == []
    assert names(first) == ["Bitcoin en"]
    assert [%{slug: "how-bitcoin-works"}] = Tags.list_for_sitemap(site, "en")

    # Two of its articles are in Spanish, then all three.
    articles |> Enum.take(2) |> Enum.each(&translation_fixture(&1, "es"))
    assert names(first, "es") == []
    assert Tags.list_for_sitemap(site, "es") == []
    assert Tags.names(tag) == %{"en" => "Bitcoin en"}

    articles |> List.last() |> translation_fixture("es")
    assert names(first, "es") == ["Bitcoin es"]
    assert Tags.names(tag) == %{"en" => "Bitcoin en", "es" => "Bitcoin es"}
  end

  test "a page moves to its keyword's address, and keeps the old ones", %{
    site: site,
    category: category
  } do
    Tags.put_tags(article_fixture(category), ["Canada", "Canadian Politics"])
    canada = Tags.get_tag(site, "canada")

    # The address of another tag, then one that leads elsewhere.
    taken = ["Canadian Politics", "Sitemaps", "How Canada's Government Works"]
    assert {:ok, canada} = Tags.put_page_keyword(canada, taken)
    assert canada.slug == "how-canadas-government-works"
    assert Tags.get_tag(site, "canada").id == canada.id
    assert Tags.list_page_keywords(site.id) == ["How Canada's Government Works"]

    assert {:ok, canada} = Tags.put_page_keyword(canada, ["Canada"])
    assert {canada.slug, canada.old_slugs} == {"canada", ["how-canadas-government-works"]}
    assert {:error, _} = Tags.put_page_keyword(canada, ["Canadian Politics"])

    # A new tag does not take the address of another's page.
    Tags.put_tags(article_fixture(category), ["How Canada's Government Works"])
    assert Tags.get_tag(site, "how-canadas-government-works-news").name =~ "How"
  end

  describe "names in texts" do
    alias RNews.News.TagNames

    test "are the name and the short form its phrases use" do
      fed = for n <- 1..20, do: "How the Fed Sets Rates #{n}"
      full = for n <- 1..20, do: "Federal Reserve History #{n}"
      assert TagNames.list("Federal Reserve", fed ++ full) == ["Federal Reserve", "fed"]
      assert TagNames.list("Federal Reserve", full) == ["Federal Reserve"]

      assert TagNames.list("Food and Drug Administration (FDA)", []) == [
               "Food and Drug Administration"
             ]
    end

    test "leave out a word that only some phrases share" do
      phrases =
        for n <- 1..30, do: "#{Enum.at(~w(Vote Law Party), rem(n, 3))} Question #{<<64 + n>>}"

      phrases = Enum.map(phrases, &String.replace(&1, "Question", ""))
      assert TagNames.list("Elections", phrases) == ["Elections"]
    end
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
