defmodule RNews.Workers.BackfillArticles do
  @moduledoc """
  Fills a category with articles about past news: one article per day, going
  back from yesterday, until `target` of them are dated before `before`.

  Each job handles one day and queues the next, so a backfill survives deploys
  and restarts. A day without a usable story is passed over.

  It writes only while there is credit to spare (`RNews.Budget`), and otherwise
  looks again every hour.

  `catch_up/3` does the same for a few days on which the daily article was not
  written, such as after an outage. Someone asks for it by hand, so it does not
  wait for credit to spare.

  Jobs keep the default 20 attempts, which spread over days, so a backfill
  waits out an outage. When the API account is out of credit, it tries again
  every half hour, for as long as it takes.
  """
  use Oban.Worker,
    queue: :backfill,
    unique: [period: :infinity, keys: [:category_id, :day], states: :incomplete]

  require Logger

  import Ecto.Query, warn: false

  alias RNews.{Budget, LLM, Repo}
  alias RNews.News.{Article, Generator}
  alias RNews.Sites.Category

  # How far back to look for stories.
  @max_days 730
  # Tries before passing over a day whose stories cannot be read.
  @tries_per_day 4
  # Dollars for an article with its translations, at most.
  @cost 0.05

  @doc "Starts writing `target` articles about past news for `category`."
  def enqueue(%Category{id: id}, target, today \\ Date.utc_today()) do
    %{category_id: id, target: target, before: "#{today}", day: "#{Date.add(today, -1)}"}
    |> new()
    |> Oban.insert()
  end

  @doc """
  Starts writing the articles `category` lacks from `first` to `last`, both past
  dates, the newest first.
  """
  def catch_up(%Category{id: id}, %Date{} = first, %Date{} = last) do
    %{category_id: id, first: "#{first}", day: "#{last}"} |> new() |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"category_id" => id} = args, attempt: attempt}) do
    day = Date.from_iso8601!(args["day"])
    category = Repo.get(Category, id)

    cond do
      is_nil(category) ->
        {:cancel, "category #{id} no longer exists"}

      not RNews.Billing.publishing?(RNews.Billing.owner(category)) ->
        {:cancel, "the account has no active subscription"}

      done?(args, category, day) ->
        :ok

      too_old?(args, day) ->
        {:cancel, "no more stories in the last #{@max_days} days"}

      count(category, &on_day(&1, day)) > 0 ->
        next_day(args, day)

      not catch_up?(args) and not Budget.affords?(:backfill, @cost) ->
        {:snooze, 3600}

      true ->
        write(category, args, day, attempt)
    end
  end

  defp catch_up?(args), do: is_map_key(args, "first")

  defp done?(%{"first" => first}, _category, day),
    do: Date.before?(day, Date.from_iso8601!(first))

  defp done?(%{"before" => before, "target" => target}, category, _day) do
    midnight = before |> Date.from_iso8601!() |> midnight()
    count(category, &where(&1, [a], a.published_at < ^midnight)) >= target
  end

  defp too_old?(%{"before" => before}, day),
    do: Date.diff(Date.from_iso8601!(before), day) > @max_days

  defp too_old?(_args, _day), do: false

  defp write(category, args, day, attempt) do
    case Generator.run_for_day(category, day) do
      {:ok, article} ->
        Logger.info("Wrote article #{article.id} for category #{category.id}, #{day}")
        next_day(args, day)

      {:skip, reason} ->
        Logger.info("No article for category #{category.id}, #{day}: #{reason}")
        next_day(args, day)

      {:error, reason} ->
        cond do
          LLM.out_of_credit?(reason) -> LLM.job_error(reason)
          pass_over?(reason, attempt) -> next_day(args, day)
          true -> {:error, inspect(reason)}
        end
    end
  end

  # When Claude or Google News is unavailable, every other day would fail too.
  defp pass_over?("Claude API " <> _, _attempt), do: false
  defp pass_over?("ANTHROPIC_API_KEY " <> _, _attempt), do: false
  defp pass_over?("Google News " <> _, _attempt), do: false
  defp pass_over?(_reason, attempt), do: attempt >= @tries_per_day

  defp next_day(args, day) do
    args |> Map.put("day", "#{Date.add(day, -1)}") |> new() |> Oban.insert()
  end

  defp count(%Category{id: id}, filter) do
    from(a in Article, where: a.category_id == ^id) |> filter.() |> Repo.aggregate(:count)
  end

  defp on_day(query, day) do
    where(
      query,
      [a],
      a.published_at >= ^midnight(day) and a.published_at < ^midnight(Date.add(day, 1))
    )
  end

  defp midnight(day), do: DateTime.new!(day, ~T[00:00:00])

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(15)
end
