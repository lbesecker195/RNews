defmodule RNews.News.LinksTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures
  import RNews.SitesFixtures

  alias RNews.News
  alias RNews.News.Links
  alias RNews.Workers.LinkArticle

  @topics ~w(football chess gardening volcano orchestra submarine pottery glacier)

  setup do
    site = site_fixture(user_scope_fixture(), %{translation_locales: ["es"]})
    category = category_fixture(site)

    for topic <- @topics, do: story(category, "News about #{topic}", topic)

    %{site: site, category: category}
  end

  defp story(category, title, topic) do
    article_fixture(category, %{
      title: title,
      summary: "The #{topic} story.",
      body: "All about #{topic}.\n\nMore about #{topic}."
    })
  end

  defp titles(article), do: for({target, _terms} <- News.list_links(article), do: target.title)

  test "links articles that share rare words, in both directions", %{category: category} do
    old = story(category, "HubSpot names a new chief", "hubspot")
    new = story(category, "HubSpot doubles its prices", "hubspot")

    assert_enqueued(worker: LinkArticle, args: %{article_id: new.id})
    assert :ok = perform_job(LinkArticle, %{article_id: new.id})

    assert [{%{title: "HubSpot doubles its prices"}, ["hubspot" | _]}] = News.list_links(old)
    assert titles(new) == ["HubSpot names a new chief"]

    # Running it again changes nothing.
    assert :ok = perform_job(LinkArticle, %{article_id: new.id})
    assert titles(new) == ["HubSpot names a new chief"]
  end

  test "two articles that are a little alike share only names worth a link" do
    one = %{
      id: 1,
      title: "HubSpot Moves Its Framework",
      summary: "",
      body: "A framework for #{words("a")}."
    }

    two = %{
      id: 2,
      title: "HubSpot Framework in January",
      summary: "",
      body: "One framework and #{words("b")}."
    }

    rest = for id <- 3..12, do: %{id: id, title: "Story", summary: "", body: words("c#{id}x")}

    assert [{2, score, ["hubspot"]}] = Links.related(one, [two | rest])
    assert score > 0.05 and score < 0.15
  end

  # Words that no other text has, each used often enough to count.
  defp words(prefix) do
    for(n <- 1..18, do: "#{prefix}word#{n}")
    |> List.duplicate(3)
    |> List.flatten()
    |> Enum.join(" ")
  end

  test "does not link articles on another site", %{category: category} do
    other = user_scope_fixture() |> site_fixture() |> category_fixture()
    story(other, "HubSpot names a new chief", "hubspot")
    new = story(category, "HubSpot doubles its prices", "hubspot")

    assert :ok = perform_job(LinkArticle, %{article_id: new.id})
    assert titles(new) == []
  end

  test "links to newer articles first, then the most alike", %{category: category} do
    [older, article, newer] =
      for days <- [3, 2, 1] do
        story(category, "Story from #{days} days ago", "pottery")
        |> Ecto.Changeset.change(
          published_at: DateTime.add(DateTime.utc_now(:second), -days, :day)
        )
        |> RNews.Repo.update!()
      end

    for {target, score} <- [{older, 0.9}, {newer, 0.1}] do
      RNews.Repo.insert!(%RNews.News.ArticleLink{
        article_id: article.id,
        target_id: target.id,
        score: score
      })
    end

    assert titles(article) == [newer.title, older.title]
  end

  test "links only to articles in the language being read", %{site: site, category: category} do
    old = story(category, "HubSpot names a new chief", "hubspot")
    new = story(category, "HubSpot doubles its prices", "hubspot")
    assert :ok = perform_job(LinkArticle, %{article_id: new.id})

    translation_fixture(new, "es", %{title: "HubSpot duplica sus precios"})
    spanish = News.get_public_article(site, new.slug, "es")
    assert titles(spanish) == []

    translation_fixture(old, "es", %{title: "HubSpot nombra a su jefe"})
    assert titles(spanish) == ["HubSpot nombra a su jefe"]
  end

  test "gives up on an article that was deleted" do
    assert {:cancel, _reason} = perform_job(LinkArticle, %{article_id: 0})
  end
end
