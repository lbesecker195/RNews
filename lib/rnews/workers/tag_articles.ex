defmodule RNews.Workers.TagArticles do
  @moduledoc """
  Gives a site's new articles their tags (`RNews.News.Tags`), some at a time.

  Its queue runs one job at a time, so each one sees the tags the last one
  added, and reuses them. Waits while the API is out of credit.
  """
  use Oban.Worker,
    queue: :tag,
    unique: [
      period: :infinity,
      keys: [:site_id],
      states: [:available, :scheduled, :retryable]
    ]

  alias RNews.News.{TagWriter, Tags}

  @batch 20
  @existing 2_000

  @doc "Tags the site's articles that have none, in a minute, so that new ones share a request."
  def enqueue(site_id),
    do: %{site_id: site_id} |> new(schedule_in: 60) |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"site_id" => site_id} = args}) do
    case Tags.list_untagged(site_id, @batch) do
      [] ->
        :ok

      articles ->
        with :ok <- tag(articles, Tags.list_names(site_id, @existing)) do
          if length(articles) == @batch, do: args |> new() |> Oban.insert(), else: :ok
        end
    end
  end

  defp tag([], _existing), do: :ok

  defp tag(articles, existing) do
    case TagWriter.tag_articles(articles, existing) do
      {:ok, tags} ->
        {done, missing} = Enum.split_with(articles, &tags[&1.id])
        Enum.each(done, &Tags.put_tags(&1, tags[&1.id]))
        one_by_one(missing, articles, existing)

      {:error, "Claude declined" <> _} ->
        one_by_one(articles, articles, existing)

      {:error, reason} ->
        RNews.LLM.job_error(reason)
    end
  end

  # Articles left out of an answer get a request each. One that is left out
  # even then stays without tags.
  defp one_by_one(missing, [_only_one], _existing), do: Enum.each(missing, &Tags.put_tags(&1, []))

  defp one_by_one(missing, _articles, existing) do
    Enum.reduce_while(missing, :ok, fn article, :ok ->
      case tag([article], existing) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(20)
end
