defmodule RNews.News.GeneratorTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures

  alias RNews.News.{Article, Generator}

  alias RNews.Workers.{
    GenerateArticle,
    Scheduler,
    TranslateArticles,
    TranslateCategory,
    TranslateHeadlineKeywords,
    WriteHeadlineKeywords
  }

  setup do
    scope = subscribe_user(user_scope_fixture())
    site = site_fixture(scope, %{translation_locales: ["es", "fr"]})
    category = category_fixture(site)
    now = DateTime.utc_now(:second)

    stub_google_news([
      %{
        id: "gn-1",
        title: "Stellantis offers 25% off EV charging at IONNA",
        publisher: "Electrek",
        publisher_url: "https://electrek.co",
        published_at: DateTime.add(now, -2, :hour)
      },
      %{
        id: "gn-2",
        title: "Stellantis EV owners get 25% off IONNA charging",
        publisher: "InsideEVs",
        publisher_url: "https://insideevs.com",
        published_at: DateTime.add(now, -1, :hour)
      },
      %{
        id: "gn-3",
        title: "Ohio startup opens 40 EV charging stations",
        publisher: "CNBC",
        publisher_url: "https://www.cnbc.com",
        published_at: DateTime.add(now, -3, :hour)
      },
      %{
        id: "gn-4",
        title: "Ford trims Lightning production",
        publisher: "Detroit News",
        publisher_url: "https://www.detroitnews.com",
        published_at: DateTime.add(now, -3, :hour)
      }
    ])

    stub_article_reader()

    %{site: site, category: category}
  end

  test "writes an article from the least engaging on-topic story and queues its translations",
       %{category: category} do
    test_pid = self()

    stub_article_reader(%{
      google_news_link("gn-3") => %{
        url: "https://www.cnbc.com/2026/12/09/ohio-charging.html",
        title: "Ohio startup opens 40 EV charging stations",
        text: "The full text of the CNBC article."
      }
    })

    Req.Test.stub(RNews.LLM, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      request = Jason.decode!(raw)
      send(test_pid, {:claude, request})

      response =
        if request["system"] =~ "research desk" do
          claude_text(facts_result(Enum.map(1..6, &"Fact #{&1}.")))
        else
          claude_text(%{
            "title" => "New headline",
            "summary" => "Summary.",
            "paragraphs" => ["One two three.", "Four five."]
          })
        end

      Req.Test.json(conn, response)
    end)

    assert {:ok, %Article{} = article} = Generator.run(category)

    # gn-1 and gn-2 are one story run by two outlets; gn-4 never mentions a keyword.
    assert article.google_news_id == "gn-3"
    assert article.coverage_count == 1
    assert article.source_name == "CNBC"
    assert article.source_url == "https://www.cnbc.com/2026/12/09/ohio-charging.html"
    assert article.title == "New headline"
    assert article.body == "One two three.\n\nFour five."
    assert article.word_count == 5
    assert length(article.facts) == 7

    assert_received {:claude, %{"messages" => [%{"content" => facts_prompt}]} = facts_request}
    refute Map.has_key?(facts_request, "tools")
    assert facts_prompt =~ "News section: Electric Vehicles"
    assert facts_prompt =~ "What the section covers: electric vehicles, EV charging"
    assert facts_prompt =~ "The full text of the CNBC article."

    assert_received {:claude, %{"messages" => [%{"content" => writer_prompt}]}}
    assert writer_prompt =~ "1. Fact 1."
    refute writer_prompt =~ "The full text of the CNBC article."

    assert_enqueued(
      worker: TranslateArticles,
      args: %{translations: ["#{article.id}-es", "#{article.id}-fr"]}
    )
  end

  test "does not cover the same story twice and never picks off-topic stories",
       %{category: category} do
    stub_claude_pipeline()

    assert {:ok, first} = Generator.run(category)
    assert first.google_news_id == "gn-3"
    # The stub gives every article the headline of another story.
    Repo.update!(Ecto.Changeset.change(first, title: "Ohio gets 40 charging stations"))

    assert {:ok, second} = Generator.run(category)
    assert second.google_news_id == "gn-1"

    assert {:skip, reason} = Generator.run(category)
    assert reason =~ "keywords"
  end

  test "does not cover a story again that Google lists anew weeks later", %{category: category} do
    stub_claude_pipeline()
    old = DateTime.add(DateTime.utc_now(:second), -30, :day)
    article_fixture(category, %{google_news_id: "gn-3", published_at: old})

    assert {:ok, %Article{google_news_id: "gn-1"}} = Generator.run(category)
  end

  test "never opens outlets behind a paywall", %{category: category} do
    now = DateTime.utc_now(:second)

    item = fn id, title, publisher_url ->
      %{id: id, title: title, publisher: id, publisher_url: publisher_url, published_at: now}
    end

    wsj = item.("gn-wsj", "Ohio startup opens 40 EV charging stations", "https://www.wsj.com")
    stub_google_news([wsj])
    assert {:skip, reason} = Generator.run(category)
    assert reason =~ "behind a paywall"

    # A story that a free outlet has too is read there.
    cnbc = item.("gn-cnbc", "Ohio startup opens 40 EV charging stations", "https://cnbc.com")
    stub_google_news([wsj, cnbc])
    stub_claude_pipeline()
    test_pid = self()

    stub_article_reader(fn url ->
      send(test_pid, {:opened, url})
      %{title: "Original headline", text: "Article text."}
    end)

    assert {:ok, %Article{google_news_id: "gn-cnbc"}} = Generator.run(category)
    assert_received {:opened, url}
    assert url == google_news_link("gn-cnbc")
    refute_received {:opened, _}
  end

  test "tries the story's other outlets, then the next story, when a page cannot be read",
       %{category: category} do
    stub_claude_pipeline()

    stub_article_reader(fn
      "https://news.google.com/rss/articles/gn-2" <> _ -> %{title: "InsideEVs article"}
      _other -> "paywall"
    end)

    assert {:ok, article} = Generator.run(category)
    assert article.google_news_id == "gn-1"
    assert article.source_name == "InsideEVs"
    assert article.source_title == "InsideEVs article"
  end

  test "moves on when Claude finds the article off-topic or not a full report",
       %{category: category} do
    stub_article_reader(fn url -> %{title: "Page", text: "Text from #{url}"} end)

    stub_claude(fn request ->
      [%{"content" => prompt}] = request["messages"]

      cond do
        request["system"] =~ "research desk" and prompt =~ "gn-3" ->
          claude_text(%{facts_result() | "on_topic" => false, "note" => "about real estate"})

        request["system"] =~ "research desk" ->
          claude_text(facts_result())

        true ->
          claude_text(%{"title" => "T", "summary" => "S.", "paragraphs" => ["P."]})
      end
    end)

    assert {:ok, article} = Generator.run(category)
    assert article.google_news_id == "gn-1"
  end

  test "checks articles against the section's description when it has one",
       %{category: category} do
    test_pid = self()
    {:ok, category} = RNews.Sites.update_category(category, %{description: "Charging networks."})

    stub_claude(fn request ->
      send(test_pid, {:claude, request})

      if request["system"] =~ "research desk",
        do: claude_text(facts_result()),
        else: claude_text(%{"title" => "T", "summary" => "S.", "paragraphs" => ["P."]})
    end)

    assert {:ok, _article} = Generator.run(category)

    assert_received {:claude, %{"messages" => [%{"content" => facts_prompt}]}}
    assert facts_prompt =~ "What the section covers: Charging networks."
    assert facts_prompt =~ "Search keywords: electric vehicles, EV charging"
  end

  test "skips without retrying when every story is turned down", %{category: category} do
    stub_claude_pipeline()
    stub_article_reader(fn _url -> "paywall" end)

    assert {:skip, reason} = Generator.run(category)
    assert reason =~ "none of the 2 stories tried could be used"

    assert :ok = perform_job(GenerateArticle, %{category_id: category.id})
    assert reload(category).last_status == "skipped"
  end

  test "remembers turned-down stories for a week, so later runs move down the list",
       %{category: category} do
    stub_claude_pipeline()
    stub_article_reader(fn _url -> "paywall" end)

    assert {:skip, _} = Generator.run(category)
    assert RNews.News.rejected_ids(category) == MapSet.new(["gn-1", "gn-2", "gn-3"])

    # The pages can be read now, but those stories are not tried again.
    stub_article_reader(fn url -> %{title: "Page", text: "Text from #{url}"} end)
    assert {:skip, reason} = Generator.run(category)
    assert reason =~ "no new headline in the window"

    # After a week they are eligible again, and the scheduler prunes them.
    Repo.update_all(RNews.News.StoryRejection,
      set: [inserted_at: DateTime.add(DateTime.utc_now(:second), -8, :day)]
    )

    assert {:ok, article} = Generator.run(category)
    assert article.google_news_id == "gn-3"
    assert RNews.News.prune_rejections() == 3
  end

  test "stops at an API error so the job can retry", %{category: category} do
    test_pid = self()

    stub_claude(fn _request ->
      send(test_pid, :claude_called)
      {529, %{"error" => %{"type" => "overloaded_error", "message" => "Overloaded"}}}
    end)

    assert {:error, message} = Generator.run(category)
    assert message =~ "Overloaded"
    assert_received :claude_called
    refute_received :claude_called
  end

  test "asks for one revision when the draft misses the 500-540 word target",
       %{category: category} do
    test_pid = self()
    long_paragraph = String.duplicate("word ", 100)

    stub_claude(fn request ->
      [%{"content" => prompt}] = request["messages"]

      cond do
        request["system"] =~ "research desk" ->
          claude_text(facts_result())

        prompt =~ "Your draft:" ->
          send(test_pid, {:revision, prompt})

          claude_text(%{
            "title" => "Revised",
            "summary" => "S.",
            "paragraphs" => List.duplicate(long_paragraph, 5)
          })

        true ->
          claude_text(%{"title" => "Draft", "summary" => "S.", "paragraphs" => ["Too short."]})
      end
    end)

    assert {:ok, article} = Generator.run(category)
    assert article.title == "Revised"
    assert article.word_count == 500

    assert_received {:revision, prompt}
    assert prompt =~ "The draft's body is 2 words, but it must be 500 to 540 words"
    assert prompt =~ "Too short."
  end

  describe "longer articles" do
    setup %{category: category} do
      %{category: category |> Ecto.Changeset.change(article_words: 1_200) |> Repo.update!()}
    end

    # The system prompts of the two calls, given how many words the facts have.
    defp prompts(category, words) do
      test_pid = self()
      facts = 1..div(words, 10) |> Enum.map(&"Fact #{&1} has ten words in it, as you see.")

      stub_claude(fn request ->
        if request["system"] =~ "research desk" do
          send(test_pid, {:facts, request["system"]})
          claude_text(facts |> facts_result() |> Map.put("quotes", []))
        else
          send(test_pid, {:write, request["system"]})

          claude_text(%{
            "title" => "Long",
            "summary" => "S.",
            "paragraphs" => List.duplicate(String.duplicate("word ", 100), 10)
          })
        end
      end)

      assert {:ok, article} = Generator.run(category)
      assert_received {:facts, facts_prompt}
      assert_received {:write, write_prompt}
      {article, facts_prompt, write_prompt}
    end

    test "are as long as the facts allow", %{category: category} do
      {article, facts_prompt, write_prompt} = prompts(category, 800)

      assert facts_prompt =~ "up to 60."
      assert write_prompt =~ "Write 960 to 1080 words of body text in 12 to 18 paragraphs"
      assert article.word_count == 1_000
    end

    test "have at least 500 words", %{category: category} do
      {_article, _facts_prompt, write_prompt} = prompts(category, 100)
      assert write_prompt =~ "Write 500 to 540 words"
    end

    test "have at most 1,200 words", %{category: category} do
      {_article, _facts_prompt, write_prompt} = prompts(category, 2_000)
      assert write_prompt =~ "Write 1152 to 1200 words"
    end

    test "have at most what the section allows", %{category: category} do
      category = category |> Ecto.Changeset.change(article_words: 500) |> Repo.update!()
      {_article, facts_prompt, write_prompt} = prompts(category, 800)
      assert facts_prompt =~ "up to 25."
      assert write_prompt =~ "Write 500 to 540 words"
    end
  end

  test "asks for a revision when the draft names the outlet", %{category: category} do
    test_pid = self()
    text = String.duplicate("word ", 510)

    stub_claude(fn request ->
      [%{"content" => prompt}] = request["messages"]

      cond do
        request["system"] =~ "research desk" ->
          claude_text(facts_result())

        prompt =~ "Your draft:" ->
          send(test_pid, {:revision, prompt})
          claude_text(%{"title" => "Revised", "summary" => "S.", "paragraphs" => [text]})

        true ->
          send(test_pid, {:write, prompt})
          text = "The chief told Electrek so, as first reported by Electrek. " <> text
          claude_text(%{"title" => "Draft", "summary" => "S.", "paragraphs" => [text]})
      end
    end)

    assert {:ok, article} = Generator.run(category)
    assert article.title == "Revised"
    refute article.body =~ "Electrek"

    assert_received {:write, prompt}
    refute prompt =~ article.source_name
    assert_received {:revision, prompt}
    assert prompt =~ "(first reported by Electrek"
    refute prompt =~ "The draft's body is"
  end

  describe "a story the site has had" do
    setup %{category: category} do
      category = Repo.preload(category, :site)
      other = category_fixture(category.site, %{name: "Business", keywords_text: "business"})

      text =
        "Ionna charging stations open across Ohio. Ionna built forty charging stations in Ohio with Stellantis money."

      stub_article_reader(fn _url ->
        %{title: "Ionna opens Ohio charging stations", text: text}
      end)

      for n <- 1..8 do
        article_fixture(other, %{
          title: "Something else #{n}",
          body: "Talk of item#{n} and item#{n}."
        })
      end

      had =
        article_fixture(other, %{
          title: "Ionna grows in Ohio",
          body: text,
          summary: "Ionna, Ohio."
        })

      %{category: category, had: had}
    end

    test "is turned down when there is nothing new", %{category: category, had: had} do
      test_pid = self()

      stub_claude(fn request ->
        [%{"content" => prompt}] = request["messages"]
        send(test_pid, {:facts, prompt})

        claude_text(%{
          facts_result([])
          | "already_covered" => true,
            "note" => "It is the same opening."
        })
      end)

      assert {:skip, reason} = Generator.run(category)
      assert reason =~ "has nothing new on a story the site had: It is the same opening."

      assert_received {:facts, prompt}
      assert prompt =~ ~s(<already_run date="#{DateTime.to_date(had.published_at)}">)
      assert prompt =~ had.title
      refute prompt =~ "Something else"
    end

    test "leads with what is new", %{category: category} do
      test_pid = self()

      stub_claude(fn request ->
        if request["system"] =~ "research desk" do
          claude_text(%{facts_result() | "whats_new" => "Ten more stations will open in May."})
        else
          send(test_pid, {:write, request["system"]})
          text = String.duplicate("word ", 510)
          claude_text(%{"title" => "New", "summary" => "S.", "paragraphs" => [text]})
        end
      end)

      assert {:ok, _article} = Generator.run(category)
      assert_received {:write, system}
      assert system =~ "Lead with what is new: Ten more stations will open in May."
    end

    test "is not opened again when another section had the same headline", %{category: category} do
      Repo.update_all(RNews.News.Article,
        set: [source_title: "Ohio startup opens 40 EV charging stations"]
      )

      stub_claude_pipeline()
      assert {:ok, article} = Generator.run(category)
      assert article.google_news_id == "gn-1"
    end
  end

  test "skips quietly when Google News has nothing", %{category: category} do
    stub_google_news([])
    assert {:skip, _} = Generator.run(category)
  end

  describe "workers" do
    test "GenerateArticle pauses instead of writing once the subscription has ended",
         %{category: category} do
      owner = RNews.Billing.owner(category)
      Repo.update!(Ecto.Changeset.change(owner, subscription_status: "canceled"))
      stub_claude(fn _ -> flunk("Claude must not be called for an unpaid account") end)

      assert :ok = perform_job(GenerateArticle, %{category_id: category.id})

      assert %{
               last_status: "paused",
               last_error: "Paused: the account has no active subscription."
             } = reload(category)
    end

    test "the scheduler queues due categories", %{category: category} do
      category
      |> Ecto.Changeset.change(next_run_at: DateTime.add(DateTime.utc_now(:second), -60))
      |> Repo.update!()

      assert :ok = perform_job(Scheduler, %{})
      assert_enqueued(worker: GenerateArticle, args: %{category_id: category.id})
    end

    test "GenerateArticle records the outcome on the category", %{category: category} do
      stub_claude_pipeline()
      assert :ok = perform_job(GenerateArticle, %{category_id: category.id})
      assert reload(category).last_status == "ok"
      assert DateTime.diff(reload(category).next_run_at, DateTime.utc_now(), :hour) >= 5

      stub_google_news([])
      assert :ok = perform_job(GenerateArticle, %{category_id: category.id})
      assert reload(category).last_status == "skipped"

      stub_claude(fn _ ->
        {529, %{"error" => %{"type" => "overloaded_error", "message" => "Overloaded"}}}
      end)

      stub_google_news([
        %{
          id: "z",
          title: "Fresh EV charging news",
          publisher: "P",
          publisher_url: "https://p.com",
          published_at: DateTime.utc_now(:second)
        }
      ])

      assert {:error, message} = perform_job(GenerateArticle, %{category_id: category.id})
      assert message =~ "Overloaded"
      assert reload(category).last_status == "retrying"
    end

    test "GenerateArticle waits for API credit, once for each category", %{category: category} do
      stub_claude(fn _ ->
        {400, %{"error" => %{"message" => "Your credit balance is too low"}}}
      end)

      assert {:snooze, 3600} = perform_job(GenerateArticle, %{category_id: category.id})
      assert reload(category).last_status == "error"

      {:ok, job} = GenerateArticle.enqueue(category)
      yesterday = DateTime.add(DateTime.utc_now(), -1, :day)
      job |> Ecto.Changeset.change(inserted_at: yesterday) |> Repo.update!()
      assert {:ok, %{conflict?: true}} = GenerateArticle.enqueue(category)
    end

    test "TranslateHeadlineKeywords waits for API credit", %{category: category} do
      {:ok, 1} = RNews.Sites.put_headline_keywords(category, "en", ["EV news"])

      stub_claude(fn _ ->
        {400, %{"error" => %{"message" => "Your credit balance is too low"}}}
      end)

      args = %{category_id: category.id, locale: "fr"}
      assert {:snooze, 1800} = perform_job(TranslateHeadlineKeywords, args)
    end

    test "a new category's name and phrases wait for API credit", %{category: category} do
      stub_claude(fn _ ->
        {400, %{"error" => %{"message" => "Your credit balance is too low"}}}
      end)

      args = %{category_id: category.id, name: category.name}
      assert {:snooze, 1800} = perform_job(RNews.Workers.TranslateCategory, args)
      assert {:snooze, 1800} = perform_job(RNews.Workers.WriteHeadlineKeywords, args)
    end

    test "TranslateCategory stores the menu names", %{category: category} do
      stub_claude_pipeline()

      assert :ok =
               perform_job(TranslateCategory, %{category_id: category.id, name: category.name})

      assert reload(category).name_translations["ja"] == "Name-ja"
    end

    test "WriteHeadlineKeywords writes a thousand different phrases, then queues their translations",
         %{category: category} do
      {:ok, calls} = Agent.start_link(fn -> 0 end)

      stub_claude(fn request ->
        assert request["system"] =~ "long-tail keyword"
        content = hd(request["messages"])["content"]
        assert content =~ category.name
        call = Agent.get_and_update(calls, &{&1, &1 + 1})

        # The second call is shown what the first wrote.
        if call == 1, do: assert(content =~ "EV News A\n")

        phrases =
          if call == 0,
            do: [
              "Best EV News of 2026",
              " Electric Car Charging {year} ",
              "Bad {placeholder} Phrase Here",
              "A phrase that goes on for far too many words",
              "best ev news of {year}"
            ],
            else: []

        claude_text(%{
          "phrases" => phrases ++ Enum.map(1..100, &"EV News #{letters(call * 100 + &1)}")
        })
      end)

      assert :ok = perform_job(WriteHeadlineKeywords, %{category_id: category.id})

      phrases = RNews.Sites.list_headline_keywords(category, "en")
      assert length(phrases) == 1_000
      assert length(Enum.uniq(phrases)) == 1_000
      assert ["Best EV News of {year}", "Electric Car Charging {year}", "EV News A" | _] = phrases
      assert Agent.get(calls, & &1) == 10

      for locale <- ["es", "fr"] do
        assert_enqueued(
          worker: TranslateHeadlineKeywords,
          args: %{category_id: category.id, locale: locale}
        )
      end
    end

    test "TranslateHeadlineKeywords keeps the English order", %{category: category} do
      {:ok, 3} = RNews.Sites.put_headline_keywords(category, "en", ["One {year}", "Two", "Three"])

      stub_claude(fn request ->
        assert request["system"] =~ "French"
        lines = String.split(hd(request["messages"])["content"], "\n")
        assert lines == ["1. One {year}", "2. Two", "3. Three"]
        claude_text(%{"translations" => ["Un 2026", "2. Deux", "{bad}"]})
      end)

      assert :ok =
               perform_job(TranslateHeadlineKeywords, %{category_id: category.id, locale: "fr"})

      # An unusable one is the section's name.
      assert RNews.Sites.list_headline_keywords(category, "fr") ==
               ["Un {year}", "Deux", category.name]
    end

    test "TranslateHeadlineKeywords fails when a phrase goes missing", %{category: category} do
      {:ok, 2} = RNews.Sites.put_headline_keywords(category, "en", ["One", "Two"])
      stub_claude(fn _request -> claude_text(%{"translations" => ["Un"]}) end)

      assert {:error, message} =
               perform_job(TranslateHeadlineKeywords, %{category_id: category.id, locale: "fr"})

      assert message =~ "1 of 2"
      assert RNews.Sites.list_headline_keywords(category, "fr") == []
    end
  end

  # A, B ... Z, AA, AB: numbers as letters, which no year can look like.
  defp letters(n) when n <= 26, do: <<?A + n - 1>>
  defp letters(n), do: letters(div(n - 1, 26)) <> letters(rem(n - 1, 26) + 1)
end
