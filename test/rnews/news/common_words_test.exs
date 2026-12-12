defmodule RNews.News.CommonWordsTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures
  import RNews.SitesFixtures

  alias RNews.News.CommonWords
  alias RNews.Workers.CountCommonWords

  defp site(locales \\ []),
    do: site_fixture(user_scope_fixture(), %{translation_locales: locales})

  defp story(category, body),
    do: article_fixture(category, %{title: "Story", summary: "Short.", body: body})

  test "finds the words most articles use, and the pairs that belong together" do
    texts =
      for n <- 1..10 do
        "The supreme court met the topic#{n}. A court#{n} of the supreme court is the one."
      end

    assert {["a", "court", "is" | _] = words, pairs} = CommonWords.count(texts)
    assert "the" in words
    refute "topic1" in words
    assert "supreme court" in pairs
    refute "topic1 a" in pairs
  end

  test "pairs of Chinese characters" do
    texts = for n <- 1..10, do: "第#{n}个望远镜在轨道上。"
    {words, pairs} = CommonWords.count(texts)
    assert "望远镜" in words
    assert "远镜" in pairs
  end

  test "saves the words of each language, and uses other sites' articles too" do
    site = site()
    other = category_fixture(site())
    category = category_fixture(site)

    for n <- 1..6 do
      article = story(if(n < 4, do: category, else: other), "The end.")
      translation_fixture(article, "es", %{body: "El final."})
    end

    # A page never counts them itself.
    assert CommonWords.get(site.id, "en") == %{words: %{}, pairs: MapSet.new()}

    for locale <- ~w(en es), do: CommonWords.refresh(site.id, locale)
    assert %{words: %{"the" => _}} = CommonWords.get(site.id, "en")
    assert %{words: %{"el" => _} = spanish} = CommonWords.get(site.id, "es")
    refute spanish["the"]

    # A site without its own uses another's.
    assert CommonWords.get(other.site_id, "es").words == spanish

    # They stay the same until they are counted again.
    for _ <- 1..6, do: story(category, "Another word.")
    refute CommonWords.get(site.id, "en").words["another"]
    CommonWords.refresh(site.id, "en")
    assert CommonWords.get(site.id, "en").words["another"]
  end

  test "counts each language once a week" do
    site = site(["es"])
    assert :ok = perform_job(CountCommonWords, %{})
    saved = fn -> Map.new(Repo.all(CommonWords), &{{&1.site_id, &1.locale}, &1.updated_at}) end
    assert Map.keys(saved.()) == [{site.id, "en"}, {site.id, "es"}]

    old = DateTime.add(DateTime.utc_now(:second), -8, :day)
    recent = DateTime.add(DateTime.utc_now(:second), -2, :day)

    for {locale, at} <- [{"en", old}, {"es", recent}] do
      CommonWords
      |> Repo.get_by!(locale: locale)
      |> Ecto.Changeset.change(updated_at: at)
      |> Repo.update!()
    end

    assert :ok = perform_job(CountCommonWords, %{})
    assert DateTime.after?(saved.()[{site.id, "en"}], recent)
    assert saved.()[{site.id, "es"}] == recent
  end
end
