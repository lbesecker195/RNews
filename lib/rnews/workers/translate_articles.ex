defmodule RNews.Workers.TranslateArticles do
  @moduledoc """
  Translates articles through Claude's Message Batches API, which costs half
  the normal price. Most batches finish within an hour, and all of them within
  24 hours.

  A job with `translations` sends them to Claude as one batch, then queues a
  job with the `batch_id`. That job waits for the batch, saves its
  translations, and sends the ones that failed again in a new batch.

  A new article's translations go at once, also when it is about a past day:
  whether there is credit for them was decided when it was written. Translations
  that articles written earlier lack are backfill: the newest of them go when
  there is credit to spare (`RNews.Budget`), and the rest wait.

  Each translation is named `"<article id>-<locale>"`, for example `"43-fr"`.

  Jobs keep the default 20 attempts, which spread over days, so translations
  catch up by themselves after an outage. When the API is out of credit they
  try again every half hour, for as long as it takes.
  """
  use Oban.Worker, queue: :translate

  require Logger

  import Ecto.Query, warn: false

  alias RNews.{Budget, LLM, Locales, News, Repo}
  alias RNews.News.{Article, ArticleTranslation, Writer}

  @poll_seconds 120
  @budget_seconds 3600
  @max_rounds 3
  @batch_size 500

  @doc "Queues the translation of `article` into each of `locales`."
  def enqueue(%Article{id: id}, locales) do
    case for(locale <- locales, locale in Locales.translations(), do: "#{id}-#{locale}") do
      [] -> :ok
      names -> %{translations: names} |> new() |> Oban.insert()
    end
  end

  @doc "Queues the translation into `locale` of the articles with these ids, #{@batch_size} to a batch."
  def enqueue_all(ids, locale) do
    for ids <- Enum.chunk_every(ids, @batch_size) do
      %{translations: Enum.map(ids, &"#{&1}-#{locale}")} |> new() |> Oban.insert!()
    end
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"translations" => names} = args}) do
    missing = missing(names)

    {news, past} =
      Enum.split_with(missing, fn {_name, article} -> Budget.recent?(article.inserted_at) end)

    past = Enum.sort_by(past, fn {_name, article} -> article.published_at end, {:desc, DateTime})
    affordable = Budget.take(past, :backfill, Budget.cost(:translation))
    now = news ++ affordable

    cond do
      missing == [] -> {:cancel, "nothing left to translate"}
      now == [] -> {:snooze, @budget_seconds}
      true -> send_batch(now, Enum.drop(past, length(affordable)), round_number(args))
    end
  end

  def perform(%Oban.Job{args: %{"batch_id" => batch_id} = args}) do
    case LLM.batch_results(batch_id) do
      {:ok, results} -> results |> save() |> send_again(round_number(args))
      :in_progress -> {:snooze, @poll_seconds}
      {:error, reason} -> {:error, reason}
    end
  end

  defp send_batch(now, later, round) do
    cost = length(now) * Budget.cost(:translation)

    with {:ok, batch_id} <- now |> requests() |> LLM.create_batch(cost) do
      waiting = new(%{batch_id: batch_id, round: round}, schedule_in: @poll_seconds)
      later = for {name, _article} <- later, do: name
      rest = if later == [], do: [], else: [new(%{translations: later, round: round})]
      Oban.insert_all([waiting | rest])
      :ok
    else
      {:error, reason} -> LLM.job_error(reason)
    end
  end

  defp requests(translations) do
    Map.new(translations, fn {name, article} ->
      {_id, locale} = parse(name)
      {name, Writer.translation_request(article, locale)}
    end)
  end

  # The translations that do not exist yet, as `{name, article}`.
  defp missing(names) do
    articles = articles(names)

    done =
      from(t in ArticleTranslation,
        where: t.article_id in ^Map.keys(articles),
        select: {t.article_id, t.locale}
      )
      |> Repo.all()
      |> MapSet.new()

    for name <- names,
        {id, locale} = parse(name),
        article = articles[id],
        {id, locale} not in done,
        do: {name, article}
  end

  # Saves a batch's translations. Returns the names of those that failed.
  defp save(results) do
    articles = results |> Map.keys() |> articles()

    for {name, result} <- results,
        {id, locale} = parse(name),
        article = articles[id],
        {:error, reason} <- [save(article, locale, result)] do
      Logger.warning("Translation #{name} failed: #{inspect(reason)}")
      name
    end
  end

  defp save(article, locale, result) do
    with {:ok, answer} <- result,
         {:ok, translated} <- Writer.read_translation(answer, article) do
      News.put_translation(article, locale, translated)
    end
  end

  defp send_again([], _round), do: :ok

  defp send_again(names, round) when round < @max_rounds do
    %{translations: names, round: round + 1} |> new() |> Oban.insert()
  end

  defp send_again(names, _round) do
    {:cancel, "gave up after #{@max_rounds} tries: #{Enum.join(names, ", ")}"}
  end

  defp round_number(args), do: Map.get(args, "round", 1)

  defp articles(names) do
    ids = names |> Enum.map(&elem(parse(&1), 0)) |> Enum.uniq()
    from(a in Article, where: a.id in ^ids) |> Repo.all() |> Map.new(&{&1.id, &1})
  end

  defp parse(name) do
    [id, locale] = String.split(name, "-", parts: 2)
    {String.to_integer(id), locale}
  end
end
