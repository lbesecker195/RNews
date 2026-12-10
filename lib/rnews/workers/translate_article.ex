defmodule RNews.Workers.TranslateArticle do
  @moduledoc "Translates one article into one locale."
  use Oban.Worker,
    queue: :translate,
    max_attempts: 5,
    unique: [period: 3600, keys: [:article_id, :locale], states: :incomplete]

  alias RNews.News
  alias RNews.News.Writer

  def enqueue(article, locales) do
    locales
    |> Enum.filter(&(&1 in RNews.Locales.translations()))
    |> Enum.map(&new(%{article_id: article.id, locale: &1}))
    |> Oban.insert_all()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"article_id" => id, "locale" => locale}}) do
    case RNews.Repo.get(RNews.News.Article, id) do
      nil ->
        {:cancel, "article #{id} no longer exists"}

      article ->
        with {:ok, translated} <- Writer.translate_article(article, locale),
             {:ok, _} <- News.put_translation(article, locale, translated) do
          :ok
        end
    end
  end

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(5)
end
