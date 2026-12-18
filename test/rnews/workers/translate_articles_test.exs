defmodule RNews.Workers.TranslateArticlesTest do
  use RNews.DataCase, async: true

  import RNews.AccountsFixtures
  import RNews.SitesFixtures

  alias RNews.{Budget, LLM}
  alias RNews.Workers.TranslateArticles

  @moduletag :capture_log

  @translation %{
    "title" => "Titre traduit",
    "summary" => "Résumé traduit.",
    "paragraphs" => ["Paragraphe un.", "Paragraphe deux."]
  }

  setup do
    site =
      site_fixture(subscribe_user(user_scope_fixture()), %{translation_locales: ["es", "fr"]})

    article = site |> category_fixture() |> article_fixture()
    # Creating the article queued its translations. These tests queue their own.
    Repo.delete_all(Oban.Job)
    %{article: article}
  end

  describe "sending" do
    test "sends every missing translation in one batch, then waits for it", %{article: article} do
      test_pid = self()
      translation_fixture(article, "es")

      Req.Test.stub(LLM, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        send(test_pid, {:batch, conn.method, conn.request_path, Jason.decode!(raw)})
        Req.Test.json(conn, %{"id" => "msgbatch_1", "processing_status" => "in_progress"})
      end)

      names = ["#{article.id}-es", "#{article.id}-fr", "#{article.id}-he", "0-fr"]
      assert :ok = perform_job(TranslateArticles, %{translations: names})

      # Spanish is already translated, and article 0 does not exist.
      assert_received {:batch, "POST", "/v1/messages/batches", %{"requests" => requests}}
      requests = Map.new(requests, &{&1["custom_id"], &1["params"]})
      assert Map.keys(requests) == ["#{article.id}-fr", "#{article.id}-he"]

      assert %{"model" => "claude-haiku-5-5", "max_tokens" => 32_000} =
               hebrew = requests["#{article.id}-he"]

      assert hebrew["system"] =~ "from English into Hebrew"
      assert [%{"role" => "user", "content" => source}] = hebrew["messages"]
      assert Jason.decode!(source)["title"] == article.title
      # Batches reject this parameter.
      refute Map.has_key?(hebrew, "fallbacks")

      assert_enqueued(worker: TranslateArticles, args: %{batch_id: "msgbatch_1", round: 1})
    end

    test "sends nothing when every translation exists", %{article: article} do
      translation_fixture(article, "fr")

      assert {:cancel, _} =
               perform_job(TranslateArticles, %{translations: ["#{article.id}-fr"]})
    end

    test "waits while the API is out of credit", %{article: article} do
      Req.Test.stub(LLM, fn conn ->
        conn
        |> Plug.Conn.put_status(400)
        |> Req.Test.json(%{"error" => %{"message" => "Your credit balance is too low"}})
      end)

      assert {:snooze, 1800} =
               perform_job(TranslateArticles, %{translations: ["#{article.id}-fr"]})
    end

    test "sends older articles only with credit to spare, the newest first", %{article: article} do
      test_pid = self()

      Req.Test.stub(LLM, fn conn ->
        {:ok, raw, conn} = Plug.Conn.read_body(conn)
        names = for request <- Jason.decode!(raw)["requests"], do: request["custom_id"]
        send(test_pid, {:batch, names})
        Req.Test.json(conn, %{"id" => "msgbatch_1"})
      end)

      category = Repo.preload(article, :category).category

      [older, old] =
        for days <- [20, 10] do
          date = DateTime.add(DateTime.utc_now(:second), -days, :day)

          category
          |> article_fixture(%{published_at: date})
          |> Ecto.Changeset.change(inserted_at: date)
          |> Repo.update!()
        end

      Repo.delete_all(Oban.Job)
      [older, old, new] = for a <- [older, old, article], do: "#{a.id}-fr"

      # Nobody knows how much credit there is, so only the news goes.
      assert :ok = perform_job(TranslateArticles, %{translations: [older, old, new], round: 2})
      assert_received {:batch, [^new]}
      assert_enqueued(worker: TranslateArticles, args: %{translations: [old, older], round: 2})
      assert {:snooze, 3600} = perform_job(TranslateArticles, %{translations: [old, older]})
      refute_received {:batch, _}

      # Enough for one of the two.
      Budget.set_balance(1.2 * Budget.rest_of_month().all + 1.5 * Budget.cost(:translation))
      assert :ok = perform_job(TranslateArticles, %{translations: [older, old]})
      assert_received {:batch, [^old]}
      assert_enqueued(worker: TranslateArticles, args: %{translations: [older]})
    end

    test "sends a new article about a past day at once", %{article: article} do
      Req.Test.stub(LLM, &Req.Test.json(&1, %{"id" => "msgbatch_1"}))
      date = DateTime.add(DateTime.utc_now(:second), -5, :day)
      article = article |> Ecto.Changeset.change(published_at: date) |> Repo.update!()

      assert :ok = perform_job(TranslateArticles, %{translations: ["#{article.id}-fr"]})
      assert_enqueued(worker: TranslateArticles, args: %{round: 1})
    end

    test "is tried again when the API turns the batch down", %{article: article} do
      Req.Test.stub(LLM, fn conn ->
        conn
        |> Plug.Conn.put_status(400)
        |> Req.Test.json(%{"error" => %{"message" => "Too many requests in the batch"}})
      end)

      assert {:error, "Claude API error 400: Too many requests in the batch"} =
               perform_job(TranslateArticles, %{translations: ["#{article.id}-fr"]})
    end
  end

  describe "collecting" do
    test "waits while the batch is in progress" do
      stub_batch("in_progress", [])
      assert {:snooze, 120} = perform_job(TranslateArticles, %{batch_id: "msgbatch_1"})
    end

    test "saves the translations and sends the failed ones again", %{article: article} do
      stub_batch("ended", [
        {"#{article.id}-fr", %{"type" => "succeeded", "message" => claude_text(@translation)}},
        {"#{article.id}-de", %{"type" => "expired"}},
        # One paragraph short.
        {"#{article.id}-it",
         %{
           "type" => "succeeded",
           "message" => claude_text(%{@translation | "paragraphs" => ["Paragrafo uno."]})
         }},
        {"#{article.id}-es",
         %{
           "type" => "succeeded",
           "message" => %{claude_text(@translation) | "stop_reason" => "max_tokens"}
         }},
        {"0-fr", %{"type" => "succeeded", "message" => claude_text(@translation)}}
      ])

      assert {:ok, _job} = perform_job(TranslateArticles, %{batch_id: "msgbatch_1", round: 1})

      assert [translation] = Repo.preload(article, :translations).translations
      assert translation.locale == "fr"
      assert translation.title == "Titre traduit"
      assert translation.body == "Paragraphe un.\n\nParagraphe deux."

      assert [%{args: %{"translations" => names, "round" => 2}}] =
               all_enqueued(worker: TranslateArticles)

      assert Enum.sort(names) == ["#{article.id}-de", "#{article.id}-es", "#{article.id}-it"]
    end

    test "finishes when every translation is saved", %{article: article} do
      stub_batch("ended", [
        {"#{article.id}-fr", %{"type" => "succeeded", "message" => claude_text(@translation)}}
      ])

      assert :ok = perform_job(TranslateArticles, %{batch_id: "msgbatch_1", round: 1})
      refute_enqueued(worker: TranslateArticles)
    end

    test "gives up on a translation after three rounds", %{article: article} do
      error = %{"error" => %{"type" => "api_error", "message" => "Internal server error"}}
      stub_batch("ended", [{"#{article.id}-fr", %{"type" => "errored", "error" => error}}])

      assert {:cancel, reason} =
               perform_job(TranslateArticles, %{batch_id: "msgbatch_1", round: 3})

      assert reason =~ "#{article.id}-fr"
      refute_enqueued(worker: TranslateArticles)
    end
  end

  # Plays the Message Batches API for a batch called msgbatch_1.
  defp stub_batch(status, results) do
    Req.Test.stub(LLM, fn %{method: "GET"} = conn ->
      case conn.request_path do
        "/v1/messages/batches/msgbatch_1" ->
          Req.Test.json(conn, %{"id" => "msgbatch_1", "processing_status" => status})

        "/v1/messages/batches/msgbatch_1/results" ->
          lines = for {name, result} <- results, do: %{"custom_id" => name, "result" => result}

          conn
          |> Plug.Conn.put_resp_content_type("application/x-jsonl")
          |> Plug.Conn.send_resp(200, Enum.map_join(lines, "\n", &Jason.encode!/1))
      end
    end)
  end
end
