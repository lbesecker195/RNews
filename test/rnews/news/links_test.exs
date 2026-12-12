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

  defp titles(article), do: Enum.map(News.list_links(article), & &1.article.title)

  test "links articles that share rare words, in both directions", %{category: category} do
    old = story(category, "HubSpot names a new chief", "hubspot")
    new = story(category, "HubSpot doubles its prices", "hubspot")

    assert_enqueued(worker: LinkArticle, args: %{article_id: new.id})
    assert :ok = perform_job(LinkArticle, %{article_id: new.id})

    assert [%{article: target, score: score}] = News.list_links(old)
    assert target.title == "HubSpot doubles its prices" and target.slug == new.slug
    assert score > 0 and score <= 1
    assert titles(new) == ["HubSpot names a new chief"]

    # Running it again changes nothing.
    assert :ok = perform_job(LinkArticle, %{article_id: new.id})
    assert titles(new) == ["HubSpot names a new chief"]
  end

  test "articles are more alike the more rare words they share" do
    one = %{id: 1, title: "HubSpot Moves Its Framework", summary: "", body: ""}
    two = %{id: 2, title: "HubSpot Framework in January", summary: "", body: ""}
    three = %{id: 3, title: "HubSpot Hires", summary: "", body: ""}
    rest = for id <- 4..12, do: %{id: id, title: "Story about #{id}x", summary: "", body: ""}

    assert [{2, high}, {3, low}] = Links.related(one, [two, three | rest])
    assert 1 > high and high > low and low > 0
  end

  test "links a whole site anew", %{site: site, category: category} do
    old = story(category, "HubSpot names a new chief", "hubspot")
    new = story(category, "HubSpot doubles its prices", "hubspot")
    [chess] = for a <- RNews.Repo.all(News.Article), a.title == "News about chess", do: a

    RNews.Repo.insert!(%News.ArticleLink{article_id: old.id, target_id: chess.id, score: 0.9})

    assert :ok = Links.refresh_site(site.id)
    assert titles(old) == ["HubSpot doubles its prices"]
    assert titles(new) == ["HubSpot names a new chief"]
  end

  test "does not link articles on another site", %{category: category} do
    other = user_scope_fixture() |> site_fixture() |> category_fixture()
    story(other, "HubSpot names a new chief", "hubspot")
    new = story(category, "HubSpot doubles its prices", "hubspot")

    assert :ok = perform_job(LinkArticle, %{article_id: new.id})
    assert titles(new) == []
  end

  test "lists older and newer articles, the most alike first", %{category: category} do
    [older, article, newer] =
      for days <- [3, 2, 1] do
        story(category, "Story from #{days} days ago", "pottery")
        |> Ecto.Changeset.change(
          published_at: DateTime.add(DateTime.utc_now(:second), -days, :day)
        )
        |> RNews.Repo.update!()
      end

    for {target, score} <- [{newer, 0.1}, {older, 0.9}] do
      RNews.Repo.insert!(%RNews.News.ArticleLink{
        article_id: article.id,
        target_id: target.id,
        score: score
      })
    end

    assert titles(article) == [older.title, newer.title]
    assert [%{article: %{published_at: date}} | _] = News.list_links(article)
    assert date == older.published_at
  end

  test "links only to articles in the language being read", %{site: site, category: category} do
    old = story(category, "HubSpot names a new chief", "hubspot")
    new = story(category, "HubSpot doubles its prices", "hubspot")
    assert :ok = perform_job(LinkArticle, %{article_id: new.id})

    translation_fixture(new, "es", %{title: "HubSpot duplica sus precios"})
    spanish = News.get_public_article(site, new.slug, "es")
    assert titles(spanish) == []

    translation_fixture(old, "es", %{title: "HubSpot nombra a su jefe"})
    assert [%{article: target}] = News.list_links(spanish)
    assert %{title: "HubSpot nombra a su jefe", locale: "es", summary: "Resumen."} = target
    assert target.category.slug == category.slug
  end

  test "gives up on an article that was deleted" do
    assert {:cancel, _reason} = perform_job(LinkArticle, %{article_id: 0})
  end
end
