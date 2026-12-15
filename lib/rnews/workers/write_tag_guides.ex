defmodule RNews.Workers.WriteTagGuides do
  @moduledoc """
  Gives every tag page (`RNews.News.Tags`) its keyword, then its guide in each
  language of its site.

  Runs twice an hour (Oban cron). The guides that are missing go to Claude as
  Message Batches, at half the normal price: first the English ones, then their
  translations. A job with the `batch_id` waits for each batch. What fails is
  missing again on the next run, up to five times.

  New guides come first, with the translations of guides written by hand
  (pinned tags). Translations of older ones, for a language added later, are
  backfill and wait for credit to spare (`RNews.Budget`).
  """
  use Oban.Worker, queue: :translate

  require Logger

  import Ecto.Query, warn: false

  alias RNews.{Budget, LLM, Locales, Repo}
  alias RNews.News.{GuideWriter, KeywordWriter, Tag, Tags, Writer}

  @poll_seconds 120
  # Guides are long, so each batch has only this many.
  @batch 1_000
  @max_guides 10_000
  # Tags that get their keyword in one request, which keeps them apart.
  @keywords 60
  @max_keywords 1_200
  @stories 12

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"batch_id" => batch_id}}) do
    case LLM.batch_results(batch_id) do
      {:ok, results} -> save(results)
      :in_progress -> {:snooze, @poll_seconds}
      {:error, reason} -> {:error, reason}
    end
  end

  def perform(_job) do
    with :ok <- choose_keywords() do
      if waiting?(), do: :ok, else: send_batches()
    end
  end

  ## Keywords

  defp choose_keywords do
    Tags.list_without_page_keyword(@max_keywords)
    |> Budget.take(:new, Budget.cost(:page_keyword))
    |> Enum.chunk_by(& &1.site_id)
    |> Enum.flat_map(&Enum.chunk_every(&1, @keywords))
    |> Enum.reduce_while(:ok, fn [%{site_id: site_id} | _] = tags, :ok ->
      names = Enum.map(tags, &{&1.id, &1.name})

      case KeywordWriter.choose(names, Tags.list_page_keywords(site_id)) do
        {:ok, keywords} ->
          Enum.each(tags, &put_keyword(&1, keywords[&1.id] || []))
          {:cont, :ok}

        {:error, reason} ->
          {:halt, {:error, reason}}
      end
    end)
  end

  defp put_keyword(tag, keywords) do
    with {:error, reason} <- Tags.put_page_keyword(tag, keywords),
         do: Logger.warning("Tag #{tag.id} (#{tag.name}) got no keyword: #{inspect(reason)}")
  end

  ## Guides

  # Whether a batch is still being written.
  defp waiting? do
    from(j in Oban.Job,
      where: j.worker == ^inspect(__MODULE__) and fragment("? \\? 'batch_id'", j.args),
      where: j.state in ["available", "scheduled", "executing", "retryable"]
    )
    |> Repo.exists?()
  end

  defp send_batches do
    {english, translations} =
      @max_guides
      |> Tags.list_without_guide()
      |> Enum.split_with(fn {_tag, locale, _written} -> locale == Locales.source() end)

    {new, old} =
      Enum.split_with(translations, fn {tag, _locale, written} ->
        tag.pinned or Budget.recent?(written)
      end)

    with :ok <- send_batches(english, :new, :guide),
         :ok <- send_batches(new, :new, :guide_translation),
         do: send_batches(old, :backfill, :guide_translation)
  end

  defp send_batches(missing, kind, what) do
    cost = Budget.cost(what)

    missing
    |> Budget.take(kind, cost)
    |> Enum.map(fn {tag, locale, _written} -> {tag, locale} end)
    |> Enum.chunk_every(@batch)
    |> Enum.reduce_while(:ok, fn missing, :ok ->
      with {:ok, batch_id} <-
             missing |> requests() |> LLM.create_batch(length(missing) * cost),
           {:ok, _job} <-
             %{batch_id: batch_id} |> new(schedule_in: @poll_seconds) |> Oban.insert() do
        {:cont, :ok}
      else
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  # Each is named "<tag id>-<locale>".
  defp requests(missing) do
    {english, translations} =
      Enum.split_with(missing, fn {_tag, locale} -> locale == Locales.source() end)

    tags = english |> Enum.map(fn {tag, _locale} -> tag end) |> Repo.preload(:site)

    guides =
      for {tag, _locale} <- Enum.uniq_by(translations, fn {tag, _locale} -> tag.id end),
          into: %{},
          do: {tag.id, Tags.get_guide(tag.id, Locales.source())}

    english =
      for tag <- tags do
        stories = Tags.list_stories(tag, @stories)

        {"#{tag.id}-#{Locales.source()}",
         GuideWriter.request(tag.name, tag.page_keyword, stories, tag.site.name)}
      end

    translations =
      for {tag, locale} <- translations, guides[tag.id] do
        {"#{tag.id}-#{locale}",
         Writer.translation_request(guides[tag.id], locale, effort: "medium")}
      end

    Map.new(english ++ translations)
  end

  defp save(results) do
    results = for {name, result} <- results, do: {parse(name), result}
    ids = results |> Enum.map(fn {{id, _locale}, _result} -> id end) |> Enum.uniq()
    ids = Repo.all(from t in Tag, where: t.id in ^ids, select: t.id)

    results
    |> Enum.group_by(fn {{id, _locale}, _result} -> id end)
    |> Map.take(ids)
    |> Enum.each(fn {id, results} ->
      english = Tags.get_guide(id, Locales.source())

      for {{id, locale}, result} <- results do
        case read(result, locale, english) do
          {:ok, guide} ->
            Tags.put_guide(id, locale, guide)

          {:error, reason} ->
            Tags.failed_guide(id, locale)
            Logger.warning("Guide of tag #{id} in #{locale} failed: #{inspect(reason)}")
        end
      end
    end)
  end

  defp read({:error, reason}, _locale, _english), do: {:error, reason}

  defp read({:ok, answer}, locale, english) do
    cond do
      locale == Locales.source() -> GuideWriter.read(answer)
      is_nil(english) -> {:error, "its English guide is gone"}
      true -> Writer.read_translation(answer, english)
    end
  end

  defp parse(name) do
    [id, locale] = String.split(name, "-", parts: 2)
    {String.to_integer(id), locale}
  end

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(25)
end
