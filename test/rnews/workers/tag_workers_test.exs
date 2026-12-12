defmodule RNews.Workers.TagWorkersTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures

  alias RNews.LLM
  alias RNews.News.{TagKeywords, Tags}
  alias RNews.Workers.{TagArticles, WriteTagKeywords}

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
