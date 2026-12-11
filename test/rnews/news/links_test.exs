defmodule RNews.News.LinksTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures
  import RNews.SitesFixtures

  alias RNews.News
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

  test "does not link articles on another site", %{category: category} do
    other = user_scope_fixture() |> site_fixture() |> category_fixture()
    story(other, "HubSpot names a new chief", "hubspot")
    new = story(category, "HubSpot doubles its prices", "hubspot")

    assert :ok = perform_job(LinkArticle, %{article_id: new.id})
    assert titles(new) == []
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
