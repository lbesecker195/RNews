defmodule RNews.Workers.TagWorkersTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures

  alias RNews.{Budget, LLM}
  alias RNews.News.{TagKeywords, Tags}
  alias RNews.Workers.{TagArticles, WriteTagGuides, WriteTagKeywords}

  @moduletag :capture_log

  setup do
    site = site_fixture(user_scope_fixture(), %{translation_locales: ["es"]})
    %{site: site, category: category_fixture(site, %{name: "Crypto"})}
  end

  # Answers each request with `fun.(prompt)`, the tags by article number.
  defp stub_tags(fun) do
    test_pid = self()

    stub_claude(fn request ->
      [%{"content" => prompt}] = request["messages"]
      send(test_pid, {:prompt, prompt})

      case fun.(prompt) do
        :refusal ->
          %{claude_text(%{}) | "stop_reason" => "refusal"}

        tags ->
          claude_text(%{"articles" => for({n, t} <- tags, do: %{"number" => n, "tags" => t})})
      end
    end)
  end

  defp tags(site), do: Tags.list_names(site.id, 100)

  describe "TagArticles" do
    test "a new article is tagged with others, once", %{site: site, category: category} do
      article_fixture(category)
      article_fixture(category)
      assert [%{args: %{"site_id" => id}}] = all_enqueued(worker: TagArticles)
      assert id == site.id
    end

    test "shows Claude the site's tags and saves its choice", %{site: site, category: category} do
      category |> article_fixture() |> Tags.put_tags(["Bitcoin", "Cryptocurrency"])
      article = article_fixture(category, %{title: "Bitcoin closes at $56,000"})
      stub_tags(fn _ -> [{1, ["Bitcoin", "Ethereum", " ", "Bitcoin"]}] end)

      assert :ok = perform_job(TagArticles, %{site_id: site.id})
      assert_received {:prompt, prompt}
      assert prompt =~ "Bitcoin (1)\nCryptocurrency (1)"
      assert prompt =~ "Article 1: Bitcoin closes at $56,000"

      assert tags(site) == [{"Bitcoin", 2}, {"Cryptocurrency", 1}, {"Ethereum", 1}]
      assert Repo.reload!(article).tagged_at

      # Nothing is left to ask about.
      assert :ok = perform_job(TagArticles, %{site_id: site.id})
      refute_received {:prompt, _}
    end

    test "asks again about an article left out of the answer", %{site: site, category: category} do
      for n <- 1..2, do: article_fixture(category, %{title: "Story #{n}"})

      stub_tags(fn prompt ->
        if prompt =~ "Article 2:", do: [{2, ["Bitcoin"]}], else: [{1, ["Ethereum"]}]
      end)

      assert :ok = perform_job(TagArticles, %{site_id: site.id})
      assert tags(site) == [{"Bitcoin", 1}, {"Ethereum", 1}]
    end

    test "one story that Claude declines does not hold up the rest", %{
      site: site,
      category: category
    } do
      for title <- ["Fine", "Declined"], do: article_fixture(category, %{title: title})
      stub_tags(&if(&1 =~ "Declined", do: :refusal, else: [{1, ["Bitcoin"]}]))

      assert :ok = perform_job(TagArticles, %{site_id: site.id})
      assert tags(site) == [{"Bitcoin", 1}]
      assert Tags.list_untagged(site.id, 10) == []
    end

    test "waits while the API is out of credit", %{site: site, category: category} do
      article_fixture(category)

      stub_claude(fn _ ->
        {400, %{"error" => %{"message" => "Your credit balance is too low"}}}
      end)

      assert {:snooze, 1800} = perform_job(TagArticles, %{site_id: site.id})
    end

    test "goes on until every article has tags", %{site: site, category: category} do
      for _ <- 1..21, do: article_fixture(category)
      Repo.delete_all(Oban.Job)
      stub_tags(fn _ -> for n <- 1..20, do: {n, ["Bitcoin"]} end)

      assert {:ok, _} = perform_job(TagArticles, %{site_id: site.id})
      assert_enqueued(worker: TagArticles, args: %{site_id: site.id})
      assert :ok = perform_job(TagArticles, %{site_id: site.id})
      assert tags(site) == [{"Bitcoin", 21}]
    end
  end

  describe "WriteTagKeywords" do
    setup %{category: category} do
      for _ <- 1..3, do: category |> article_fixture() |> Tags.put_tags(["Bitcoin"])
      [{tag, _} | _] = Tags.list_without_keywords(1)
      %{tag: tag}
    end

    test "asks for every language in one batch, then waits for it", %{tag: tag} do
      test_pid = self()

      Req.Test.stub(LLM, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        if raw != "", do: send(test_pid, {:batch, conn.request_path, Jason.decode!(raw)})
        Req.Test.json(conn, %{"id" => "msgbatch_1", "processing_status" => "in_progress"})
      end)

      assert {:ok, _} = perform_job(WriteTagKeywords, %{})
      assert_received {:batch, "/v1/messages/batches", %{"requests" => requests}}
      requests = Map.new(requests, &{&1["custom_id"], &1["params"]})
      assert Map.keys(requests) == ["#{tag.id}-en", "#{tag.id}-es"]
      assert requests["#{tag.id}-es"]["system"] =~ "in Spanish"
      assert requests["#{tag.id}-es"]["system"] =~ "Every phrase has the topic's name in it"
      assert_enqueued(worker: WriteTagKeywords, args: %{batch_id: "msgbatch_1"})

      # The next run leaves it alone.
      assert :ok = perform_job(WriteTagKeywords, %{})
      refute_received {:batch, _, _}

      assert {:snooze, 120} = perform_job(WriteTagKeywords, %{batch_id: "msgbatch_1"})
    end

    test "leaves a language added later until there is credit to spare", %{tag: tag} do
      Req.Test.stub(LLM, &Req.Test.json(&1, %{"id" => "msgbatch_1"}))
      Tags.put_keywords(tag.id, "en", %{name: "Bitcoin", phrases: []})
      Repo.update_all(TagKeywords, set: [updated_at: ~U[2026-01-01 00:00:00Z]])

      assert :ok = perform_job(WriteTagKeywords, %{})
      refute_enqueued(worker: WriteTagKeywords)

      Budget.set_balance(1_000)
      assert {:ok, _} = perform_job(WriteTagKeywords, %{})
    end

    test "asks for a pinned tag's languages however old it is", %{site: site} do
      test_pid = self()

      Req.Test.stub(LLM, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:batch, Jason.decode!(raw)})
        Req.Test.json(conn, %{"id" => "msgbatch_1"})
      end)

      guide = %{
        title: "T",
        summary: "S",
        body: "B",
        name: "Web Analytics",
        keywords: ["web analytics"]
      }

      {:ok, pinned} = Tags.pin(site, guide)
      Repo.update_all(TagKeywords, set: [updated_at: ~U[2026-01-01 00:00:00Z]])

      assert {:ok, _} = perform_job(WriteTagKeywords, %{})
      assert_received {:batch, %{"requests" => requests}}
      assert "#{pinned.id}-es" in Enum.map(requests, & &1["custom_id"])
    end

    test "saves the phrases, and leaves what failed for the next run", %{tag: tag} do
      phrases = for n <- 1..50, do: "Bitcoin Question #{n}"
      answer = claude_text(%{"name" => "Bitcoin", "phrases" => phrases})

      stub_results([
        {"#{tag.id}-en", %{"type" => "succeeded", "message" => answer}},
        {"#{tag.id}-es", %{"type" => "expired"}},
        {"0-en", %{"type" => "succeeded", "message" => answer}}
      ])

      assert :ok = perform_job(WriteTagKeywords, %{batch_id: "msgbatch_1"})
      assert [%{locale: "en", name: "Bitcoin", phrases: ^phrases}] = Repo.all(TagKeywords)
      assert [{_, "es"}] = Tags.list_without_keywords(10)

      # Declined for good: its links show the tag's name.
      refusal = %{answer | "stop_reason" => "refusal"}
      stub_results([{"#{tag.id}-es", %{"type" => "succeeded", "message" => refusal}}])
      assert :ok = perform_job(WriteTagKeywords, %{batch_id: "msgbatch_2"})
      assert Tags.list_without_keywords(10) == []
    end
  end

  describe "WriteTagGuides" do
    setup %{site: site, category: category} do
      for n <- 1..3 do
        article = article_fixture(category, %{title: "Story #{n}", facts: ["Fact #{n}"]})
        translation_fixture(article, "es")
        Tags.put_tags(article, ["Bitcoin", "Coinbase"])
      end

      for tag <- ["bitcoin", "coinbase"], locale <- ["en", "es"] do
        tag = Tags.get_tag(site, tag)
        Tags.put_keywords(tag.id, locale, %{name: tag.name, phrases: ["#{tag.name} News"]})
      end

      %{tag: Tags.get_tag(site, "bitcoin")}
    end

    # Answers the request for keywords, and sends each batch to the test.
    defp stub_guides do
      test_pid = self()

      Req.Test.stub(LLM, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        body = Jason.decode!(raw)

        if conn.request_path == "/v1/messages/batches" do
          requests = Map.new(body["requests"], &{&1["custom_id"], &1["params"]})
          send(test_pid, {:batch, requests})
          Req.Test.json(conn, %{"id" => "msgbatch_1"})
        else
          topics = [
            %{"number" => 1, "keyword" => "Bitcoin News?", "ideas" => []},
            %{"number" => 2, "keyword" => "Bitcoin News", "ideas" => ["How Coinbase Makes Money"]}
          ]

          Req.Test.json(conn, claude_text(%{"topics" => topics}))
        end
      end)
    end

    defp succeeded(answer), do: %{"type" => "succeeded", "message" => claude_text(answer)}

    test "gives tags a keyword, then a guide in English, then its translations", %{
      site: site,
      tag: tag
    } do
      stub_guides()
      assert :ok = perform_job(WriteTagGuides, %{})

      assert %{page_keyword: "Bitcoin News", slug: "bitcoin-news"} = Repo.reload!(tag)
      # The first one is taken.
      assert %{page_keyword: "How Coinbase Makes Money"} = Tags.get_tag(site, "coinbase")

      english = "#{tag.id}-en"
      assert_received {:batch, %{^english => request} = requests}
      assert map_size(requests) == 2
      assert request["model"] == "claude-opus-5-5"
      assert request["system"] =~ ~s(people who search for "Bitcoin News")
      assert [%{"content" => prompt}] = request["messages"]
      assert prompt =~ "Story 3\n- Fact 3"
      assert_enqueued(worker: WriteTagGuides, args: %{batch_id: "msgbatch_1"})

      # The next run waits for that batch.
      assert :ok = perform_job(WriteTagGuides, %{})
      refute_received {:batch, _}

      text = "Opening.\n## Inside\n" <> String.duplicate("word ", 1_900)
      summary = "Where the price of bitcoin comes from, and what moves it."
      guide = %{"title" => "Bitcoin News: A", "summary" => summary, "text" => text}
      stub_results([{english, succeeded(guide)}, {"0-en", succeeded(guide)}])
      assert :ok = perform_job(WriteTagGuides, %{batch_id: "msgbatch_1"})

      assert %{title: "Bitcoin News: A", names: ["Bitcoin"]} =
               guide = Tags.get_guide(tag.id, "en")

      assert "Opening.\n\n## Inside\n\nword word" <> _ = guide.body

      Repo.delete_all(Oban.Job)
      stub_guides()
      assert :ok = perform_job(WriteTagGuides, %{})
      spanish = "#{tag.id}-es"
      assert_received {:batch, %{^spanish => request}}
      assert request["model"] == LLM.model()
      assert request["system"] =~ "into Spanish"

      # The heading stays one, whatever the translation makes of it.
      text = String.duplicate("palabra ", 1_900) |> String.trim()
      answer = %{"title" => "T", "summary" => "S", "paragraphs" => ["Uno.", "Dentro", text]}
      stub_results([{spanish, succeeded(answer)}])
      assert :ok = perform_job(WriteTagGuides, %{batch_id: "msgbatch_2"})
      assert Tags.get_guide(tag.id, "es").body == "Uno.\n\n## Dentro\n\n" <> text
      assert [{%{name: "Coinbase"}, "en", nil}] = Tags.list_without_guide(10)
    end

    test "leaves older guides in a new language until there is credit to spare", %{
      site: site,
      tag: tag
    } do
      {:ok, _} = Tags.put_page_keyword(tag, ["Bitcoin News"])
      {:ok, _} = site |> Tags.get_tag("coinbase") |> Tags.put_page_keyword(["Coinbase Fees"])
      Tags.put_guide(tag.id, "en", %{title: "T", summary: "S", body: "One."})
      Repo.update_all(RNews.News.TagGuide, set: [inserted_at: ~U[2026-01-01 00:00:00Z]])
      spanish = "#{tag.id}-es"

      stub_guides()
      assert :ok = perform_job(WriteTagGuides, %{})
      # The other tag is new.
      assert_received {:batch, english}
      refute Map.has_key?(english, spanish)
      refute_received {:batch, _}

      Repo.delete_all(Oban.Job)
      Budget.set_balance(1_000)
      assert :ok = perform_job(WriteTagGuides, %{})
      assert_received {:batch, %{^spanish => _}}
    end

    test "translates a guide written by hand however old it is", %{site: site} do
      guide = %{
        title: "T",
        summary: "S",
        body: "One.",
        name: "Web Analytics",
        keywords: ["web analytics"]
      }

      {:ok, pinned} = Tags.pin(site, guide)
      Tags.put_keywords(pinned.id, "es", %{name: "Analítica web", phrases: []})
      Repo.update_all(RNews.News.TagGuide, set: [inserted_at: ~U[2026-01-01 00:00:00Z]])
      spanish = "#{pinned.id}-es"

      stub_guides()
      assert :ok = perform_job(WriteTagGuides, %{})
      assert_received {:batch, %{^spanish => request}}
      assert request["system"] =~ "Keep Markdown as it is"
    end

    test "leaves out a translation with a stub or English in it", %{tag: tag} do
      {:ok, _} = Tags.put_page_keyword(tag, ["Bitcoin News"])
      spanish = "#{tag.id}-es"
      english = String.duplicate("word ", 60) |> String.trim()
      full = String.duplicate("palabra ", 60) |> String.trim()
      answer = &%{"title" => "T", "summary" => "S", "paragraphs" => ["Uno.", &1]}

      # Its English guide may be gone by then.
      stub_results([{spanish, succeeded(answer.(full))}])
      assert :ok = perform_job(WriteTagGuides, %{batch_id: "msgbatch_1"})
      assert Tags.get_guide(tag.id, "es") == nil

      Tags.put_guide(tag.id, "en", %{title: "T", summary: "S", body: "One.\n\n" <> english})

      for {text, saved?} <- [{"x", false}, {english, false}, {full, true}] do
        stub_results([{spanish, succeeded(answer.(text))}])
        assert :ok = perform_job(WriteTagGuides, %{batch_id: "msgbatch_1"})
        assert is_map(Tags.get_guide(tag.id, "es")) == saved?
      end
    end

    test "asks again for a guide that cannot be used, five times", %{tag: tag} do
      {:ok, _} = Tags.put_page_keyword(tag, ["Bitcoin News"])
      text = "Opening.\n## Inside\n" <> String.duplicate("word ", 1_900)
      short = %{"title" => "Bitcoin News: A", "summary" => "x", "text" => text}
      stub_results([{"#{tag.id}-en", succeeded(short)}])

      for _ <- 1..5 do
        assert [{_tag, "en", nil}] = Tags.list_without_guide(10)
        assert :ok = perform_job(WriteTagGuides, %{batch_id: "msgbatch_1"})
        assert Tags.get_guide(tag.id, "en") == nil
      end

      assert Tags.list_without_guide(10) == []
    end
  end

  defp stub_results(results) do
    Req.Test.stub(LLM, fn conn ->
      if String.ends_with?(conn.request_path, "/results") do
        lines =
          for {name, result} <- results,
              do: Jason.encode!(%{"custom_id" => name, "result" => result}) <> "\n"

        Plug.Conn.send_resp(conn, 200, Enum.join(lines))
      else
        Req.Test.json(conn, %{"id" => "msgbatch", "processing_status" => "ended"})
      end
    end)
  end
end
