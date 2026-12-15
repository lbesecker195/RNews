defmodule RNews.Workers.WriteTagKeywords do
  @moduledoc """
  Writes the name and search phrases of every tag that is ready for its page
  (`RNews.News.Tags`), in each language of its site.

  Runs twice an hour (Oban cron), and sends all that are missing to Claude as
  one Message Batch, at half the normal price. A second job with the
  `batch_id` waits for it. What fails is missing again on the next run.

  New tags come first, and pinned ones are always new. Those that lack only a
  language added later are backfill, and wait for credit to spare
  (`RNews.Budget`).
  """
  use Oban.Worker, queue: :translate

  require Logger

  import Ecto.Query, warn: false

  alias RNews.{Budget, LLM, Repo}
  alias RNews.News.{Tag, TagWriter, Tags}

  @poll_seconds 120
  @max_requests 5_000

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"batch_id" => batch_id}}) do
    case LLM.batch_results(batch_id) do
      {:ok, results} -> save(results)
      :in_progress -> {:snooze, @poll_seconds}
      {:error, reason} -> {:error, reason}
    end
  end

  def perform(_job) do
    cost = Budget.cost(:tag_keywords)
    missing = if waiting?(), do: [], else: Tags.list_without_keywords(@max_requests)
    {new, old} = Enum.split_with(missing, fn {tag, _locale} -> new?(tag) end)
    missing = Budget.take(new, :new, cost) ++ Budget.take(old, :backfill, cost)

    with [_ | _] <- missing,
         {:ok, batch_id} <- missing |> requests() |> LLM.create_batch(length(missing) * cost) do
      %{batch_id: batch_id} |> new(schedule_in: @poll_seconds) |> Oban.insert()
    else
      [] -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  # Whether a tag got its first names just now, has none yet, or is pinned.
  defp new?(tag), do: tag.pinned or Enum.all?(tag.keywords, &Budget.recent?(&1.updated_at))

  # Whether the last batch is still being written.
  defp waiting? do
    from(j in Oban.Job,
      where: j.worker == ^inspect(__MODULE__) and fragment("? \\? 'batch_id'", j.args),
      where: j.state in ["available", "scheduled", "executing", "retryable"]
    )
    |> Repo.exists?()
  end

  # Each is named "<tag id>-<locale>".
  defp requests(missing) do
    headlines =
      missing |> Enum.map(fn {tag, _locale} -> tag.id end) |> Enum.uniq() |> Tags.headlines()

    Map.new(missing, fn {tag, locale} ->
      {"#{tag.id}-#{locale}", TagWriter.keywords_request(tag.name, headlines[tag.id], locale)}
    end)
  end

  defp save(results) do
    results = for {name, result} <- results, do: {parse(name), read(result)}
    ids = results |> Enum.map(fn {{id, _locale}, _result} -> id end) |> Enum.uniq()
    names = Repo.all(from t in Tag, where: t.id in ^ids, select: {t.id, t.name}) |> Map.new()

    for {{id, locale}, result} <- results, names[id] do
      case result do
        {:ok, keywords} ->
          Tags.put_keywords(id, locale, keywords)

        # It would decline again. Links show the tag's name instead.
        {:error, "Claude declined" <> _} ->
          Tags.put_keywords(id, locale, %{name: names[id], phrases: []})

        {:error, reason} ->
          Logger.warning("Search phrases of tag #{id} in #{locale} failed: #{inspect(reason)}")
      end
    end

    :ok
  end

  defp read({:ok, answer}), do: TagWriter.read_keywords(answer)
  defp read(error), do: error

  defp parse(name) do
    [id, locale] = String.split(name, "-", parts: 2)
    {String.to_integer(id), locale}
  end
end
