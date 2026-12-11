defmodule RNews.News.ArchiveImportTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures

  alias RNews.News
  alias RNews.News.ArchiveImport
  alias RNewsWeb.Site.Paths

  setup do
    site = site_fixture(user_scope_fixture(), %{translation_locales: ["fr", "ja"]})
    category_fixture(site, %{name: "AI", keywords_text: "artificial intelligence"})
    %{site: site}
  end

  defp story(language, attrs \\ %{}) do
    Map.merge(
      %{
        "translation_key" => "robots",
        "language" => language,
        "slug" => "robots-learn-to-cook",
        "category" => "AI",
        "headline" => "Robots learn to cook",
        "standfirst" => "A **short** summary.",
        "body" => "Text.",
        "issue_date" => "2026-09-05",
        "published_at" => "2026-09-06T00:55:56.349+02:00",
        "source_url" => "https://example.org/robots",
        "source_name" => "Example",
        "source_title" => "Robots cook"
      },
      attrs
    )
  end

  test "imports a story at its old address, in the languages the site has", %{site: site} do
    body = """
    Robots **learn** to *cook*, says `MIT`.
    It [works](https://example.org/a).

    ## What *next* {#what-next}
    Kitchens.

    - one
    - **two**

    1) first
    2) second
    """

    stories = [
      story("en", %{"body" => body}),
      story("fr", %{"headline" => "Les robots cuisinent", "body" => "Un **texte**."}),
      story("bn", %{"headline" => "রোবট রান্না শেখে"}),
      story("pt", %{"translation_key" => "other", "slug" => "sem-ingles"})
    ]

    assert ArchiveImport.import_stories(site, stories) ==
             %{articles: 1, translations: 1, skipped: ["sem-ingles: no English version"]}

    article = News.get_public_article(site, "robots-learn-to-cook", "en")
    assert Paths.article_path("en", article) == "/en/ai/robots-learn-to-cook/2026-09-05"
    assert article.published_at == ~U[2026-09-05 22:55:56Z]
    assert article.summary == "A short summary."
    assert article.source_name == "Example"

    assert article.body ==
             "Robots learn to cook, says MIT. It works.\n\n## What next\n\nKitchens.\n\n" <>
               "- one\n- two\n\n1. first\n2. second"

    french = News.get_public_article(site, "robots-learn-to-cook", "fr")
    assert french.translated? and french.title == "Les robots cuisinent"
    assert french.body == "Un texte."
    refute News.get_public_article(site, "robots-learn-to-cook", "ja").translated?

    assert_enqueued(worker: RNews.Workers.LinkArticle, args: %{article_id: article.id})
    refute_enqueued(worker: RNews.Workers.TranslateArticles)

    # Safe to run again.
    assert ArchiveImport.import_stories(site, stories) ==
             %{articles: 0, translations: 0, skipped: ["sem-ingles: no English version"]}
  end

  test "a story already on the site gets the languages the site has added", %{site: site} do
    stories = [
      story("en"),
      story("fr", %{"headline" => "Les robots cuisinent"}),
      story("bn", %{"headline" => "রোবট রান্না শেখে"})
    ]

    assert %{articles: 1, translations: 1} = ArchiveImport.import_stories(site, stories)
    article = News.get_public_article(site, "robots-learn-to-cook", "fr")
    {:ok, _} = News.put_translation(article, "fr", %{title: "Corrigé", summary: "s", body: "b"})

    site =
      site |> Ecto.Changeset.change(translation_locales: ["fr", "bn"]) |> RNews.Repo.update!()

    assert ArchiveImport.import_stories(site, stories) ==
             %{articles: 0, translations: 1, skipped: []}

    assert News.get_public_article(site, article.slug, "bn").title == "রোবট রান্না শেখে"
    assert News.get_public_article(site, article.slug, "fr").title == "Corrigé"
  end

  test "another article with the story's slug is left alone", %{site: site} do
    ArchiveImport.import_stories(site, [story("en")])

    assert %{articles: 0, translations: 0, skipped: ["robots-learn-to-cook: already on" <> _]} =
             ArchiveImport.import_stories(site, [
               story("en", %{"issue_date" => "2026-09-20"}),
               story("fr", %{"issue_date" => "2026-09-20"})
             ])
  end

  test "a story's category may have been renamed since", %{site: site} do
    [category] = RNews.Sites.list_public_categories(site)
    {:ok, _} = RNews.Sites.update_category(category, %{slug: "machine-minds"})

    assert %{articles: 1} = ArchiveImport.import_stories(site, [story("en")])
    article = News.get_public_article(site, "robots-learn-to-cook", "en")

    assert Paths.article_path("en", article) ==
             "/en/machine-minds/robots-learn-to-cook/2026-09-05"
  end

  test "a story published on another day in UTC keeps its issue date", %{site: site} do
    ArchiveImport.import_stories(site, [story("en", %{"published_at" => "2026-09-07T10:00:00Z"})])

    assert News.get_public_article(site, "robots-learn-to-cook", "en").published_at ==
             ~U[2026-09-05 12:00:00Z]
  end

  test "skips a story in a category the site does not have", %{site: site} do
    assert %{articles: 0, skipped: [reason]} =
             ArchiveImport.import_stories(site, [story("en", %{"category" => "Sports"})])

    assert reason =~ "no category"
  end

  @tag :tmp_dir
  test "reads the older app's export", %{site: site, tmp_dir: dir} do
    path = Path.join(dir, "stories.jsonl")
    File.write!(path, Enum.map_join([story("en"), story("fr")], "\n", &Jason.encode!/1) <> "\n")

    assert %{articles: 1, translations: 1} = ArchiveImport.run(site.slug, path)
  end
end
