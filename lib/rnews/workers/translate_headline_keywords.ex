defmodule RNews.Workers.TranslateHeadlineKeywords do
  @moduledoc """
  Translates a category's English search phrases into one language, in the
  same order, so an article's phrase there translates its English one. Until
  it is done, the language keeps the phrases it had. Waits while the API is out
  of credit.
  """
  use Oban.Worker,
    queue: :translate,
    max_attempts: 5,
    unique: [period: 60, keys: [:category_id, :locale], states: [:available, :scheduled]]

  alias RNews.Sites
  alias RNews.Sites.Category

  def enqueue(%Category{id: id}, locale),
    do: %{category_id: id, locale: locale} |> new() |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"category_id" => id, "locale" => locale}}) do
    with %Category{} = category <- RNews.Repo.get(Category, id),
         [_ | _] = english <- Sites.list_headline_keywords(category, "en") do
      with {:ok, phrases} <-
             RNews.News.Writer.translate_headline_keywords(category, english, locale),
           {:ok, _count} <- Sites.put_headline_keywords(category, locale, phrases) do
        :ok
      else
        {:error, reason} -> RNews.LLM.job_error(reason)
      end
    else
      nil -> {:cancel, "category #{id} no longer exists"}
      [] -> {:cancel, "category #{id} has no English phrases yet"}
    end
  end
end
