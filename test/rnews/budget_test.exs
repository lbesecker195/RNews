defmodule RNews.BudgetTest do
  # Not async, as some tests set the monthly credit for the whole app.
  use RNews.DataCase

  import RNews.AccountsFixtures

  alias RNews.{Budget, LLM}
  alias RNews.Budget.{Balance, Spending}
  alias RNews.Workers.GenerateArticle

  # One section that publishes once a day, in English and Spanish.
  defp daily_section(attrs \\ %{}) do
    site = site_fixture(subscribe_user(user_scope_fixture()), %{translation_locales: ["es"]})
    category = category_fixture(site, Enum.into(attrs, %{interval_hours: 24}))
    Repo.delete_all(Oban.Job)
    category
  end

  defp monthly_credit(amount) do
    Application.put_env(:rnews, Budget, monthly_credit: amount)
    on_exit(fn -> Application.delete_env(:rnews, Budget) end)
  end

  # As if everything known about the balance was from `days` ago.
  defp age_balances(days) do
    Repo.update_all(Balance, set: [inserted_at: DateTime.add(DateTime.utc_now(), -days, :day)])
  end

  describe "next_credit/1" do
    test "is the next 18th" do
      assert Budget.next_credit(~U[2026-12-14 22:00:00Z]) == ~U[2026-12-18 00:00:00Z]
      assert Budget.next_credit(~U[2026-12-18 00:00:00Z]) == ~U[2027-01-18 00:00:00Z]
      assert Budget.next_credit(~U[2027-01-05 10:00:00Z]) == ~U[2027-01-18 00:00:00Z]
      assert Budget.next_credit(~U[2027-01-31 10:00:00Z]) == ~U[2027-02-18 00:00:00Z]
    end
  end

  describe "rest_of_month/1" do
    test "adds up the sections that publish until the next 18th" do
      daily_section()
      article = Budget.cost(:article) + Budget.cost(:translation)

      rest = Budget.rest_of_month(~U[2026-12-08 00:00:00Z])
      assert_in_delta rest.articles, 10 * article, 1.0e-9
      assert rest.all > rest.articles

      # Twice a day and twice as long.
      daily_section(%{interval_hours: 12})
      |> Ecto.Changeset.change(article_words: 1_000)
      |> Repo.update!()

      assert_in_delta Budget.rest_of_month(~U[2026-12-08 00:00:00Z]).articles,
                      50 * article,
                      1.0e-9
    end

    test "goes by how long a section's last articles are" do
      section = daily_section()
      before = Budget.rest_of_month(~U[2026-12-08 00:00:00Z]).articles

      for words <- [600, 800],
          do: article_fixture(section, %{body: String.duplicate("w ", words)})

      Repo.delete_all(Oban.Job)

      assert_in_delta Budget.rest_of_month(~U[2026-12-08 00:00:00Z]).articles,
                      before * 1.4,
                      1.0e-9
    end

    test "leaves out sections that do not publish" do
      daily_section(%{enabled: false})
      category_fixture(site_fixture(user_scope_fixture()))
      assert %{articles: +0.0, all: +0.0} = Budget.rest_of_month()
    end
  end

  describe "balance/0" do
    test "is what was left less what was spent since" do
      assert Budget.balance() == nil
      Budget.spent(5)
      Budget.set_balance(60)
      assert Budget.balance() == 60.0
      Budget.spent(1.5)
      # A batch counts with its expected cost until it is done.
      Budget.spent(10, "msgbatch_1")
      assert_in_delta Budget.balance(), 48.5, 1.0e-9
      Budget.batch_done("msgbatch_1", 8)
      assert_in_delta Budget.balance(), 50.5, 1.0e-9
    end

    test "is nothing once a call fails for want of credit, then unknown when one works" do
      Budget.set_balance(60)

      stub_claude(fn _ ->
        {400, %{"error" => %{"message" => "Your credit balance is too low"}}}
      end)

      assert {:error, _} = LLM.json("s", "u", %{})
      assert {:error, _} = LLM.create_batch(%{"1-es" => %{}}, 1)
      assert Budget.balance() == 0.0
      assert Repo.aggregate(Balance, :count) == 2

      stub_claude(fn _ -> claude_text(%{}) end)
      assert {:ok, _} = LLM.json("s", "u", %{})
      assert Budget.balance() == nil
    end

    test "has the monthly credit as soon as a call works on or after the 18th" do
      monthly_credit(60)
      Budget.set_balance(2)
      Budget.ran_out()
      age_balances(40)

      Budget.spent(1)
      assert Budget.balance() == 59.0
      # Once a month.
      Budget.spent(1)
      assert Budget.balance() == 58.0

      # What somebody adds before the next 18th is not known.
      Budget.ran_out()
      Budget.spent(1)
      assert Budget.balance() == nil
    end

    test "keeps what was left when that is more than the monthly credit" do
      monthly_credit(60)
      Budget.set_balance(200)
      age_balances(40)
      Budget.spent(1)
      assert Budget.balance() == 199.0
    end
  end

  describe "calls to Claude" do
    test "are paid by the token, and batches half of that" do
      usage = %{"input_tokens" => 1_000_000, "output_tokens" => 100_000}
      stub_claude(fn _ -> %{claude_text(%{}) | "usage" => usage} end)
      assert {:ok, _} = LLM.json("s", "u", %{})
      assert [%{cost: cost, batch_id: nil}] = Repo.all(Spending)
      assert_in_delta cost, 0.15, 1.0e-9

      message = %{claude_text(%{}) | "usage" => usage, "model" => "claude-opus-5-5"}
      result = %{"type" => "succeeded", "message" => message}

      Req.Test.stub(LLM, fn conn ->
        if String.ends_with?(conn.request_path, "/results") do
          lines =
            for n <- 1..2, do: Jason.encode!(%{"custom_id" => "#{n}-es", "result" => result})

          expired = Jason.encode!(%{"custom_id" => "3-es", "result" => %{"type" => "expired"}})
          Plug.Conn.send_resp(conn, 200, Enum.join([expired | lines], "\n"))
        else
          Req.Test.json(conn, %{"id" => "msgbatch_1", "processing_status" => "ended"})
        end
      end)

      assert {:ok, "msgbatch_1"} = LLM.create_batch(%{"1-es" => %{}}, 0.25)
      assert Repo.get_by!(Spending, batch_id: "msgbatch_1").cost == 0.25
      assert {:ok, %{"3-es" => {:error, _}}} = LLM.batch_results("msgbatch_1")
      assert_in_delta Repo.get_by!(Spending, batch_id: "msgbatch_1").cost, 6.0, 1.0e-9
    end
  end

  describe "take/3" do
    setup do
      daily_section()
      %{rest: Budget.rest_of_month()}
    end

    test "gives backfill only what is left above 1.2 times the rest of the month", %{rest: rest} do
      Budget.set_balance(1.2 * rest.all - 0.01)
      assert Budget.take([1, 2, 3], :backfill, 0.5) == []

      Budget.set_balance(1.2 * rest.all + 1.1)
      assert Budget.take([1, 2, 3], :backfill, 0.5) == [1, 2]
      assert Budget.affords?(:backfill, 1)
      refute Budget.affords?(:backfill, 2)
    end

    test "gives new topics what the daily articles leave", %{rest: rest} do
      Budget.set_balance(rest.articles + 1.1)
      assert Budget.take([1, 2, 3], :new, 0.5) == [1, 2]
      Budget.set_balance(rest.articles / 2)
      assert Budget.take([1, 2, 3], :new, 0.5) == []
    end

    test "has no backfill while the balance is unknown" do
      assert Budget.take([1, 2, 3], :new, 0.5) == [1, 2, 3]
      assert Budget.take([1, 2, 3], :backfill, 0.5) == []
    end

    test "gives nothing while an article of the day waits" do
      Budget.set_balance(1_000)
      assert Budget.affords?(:backfill, 1)
      {:ok, _job} = GenerateArticle.enqueue(daily_section())
      refute Budget.affords?(:backfill, 1)
      refute Budget.affords?(:new, 1)
    end
  end

  test "report/0 says what is left and what it has to cover" do
    daily_section()
    assert Budget.report() =~ "Claude credit left:          not known"
    Budget.set_balance(60)
    assert Budget.report() =~ "Claude credit left:          $60.00"
    assert Budget.report() =~ "Articles of the day waiting: no"
  end
end
