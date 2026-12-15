defmodule RNews.Workers.WriteHeadlineKeywords do
  @moduledoc """
  Writes the thousand English search phrases shown above a category's
  headlines, then queues their translation into each of its site's languages
  (`RNews.Workers.TranslateHeadlineKeywords`). See
  `RNews.Sites.headline_keyword/3`. Waits while the API is out of credit.
  """
  use Oban.Worker,
    queue: :translate,
    max_attempts: 5,
    unique: [period: 60, keys: [:category_id], states: [:available, :scheduled]]

  alias RNews.Repo
  alias RNews.Sites.{Category, Site}
  alias RNews.Workers.TranslateHeadlineKeywords

  def enqueue(%Category{id: id}), do: %{category_id: id} |> new() |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"category_id" => id}}) do
    case Repo.get(Category, id) do
      nil ->
        {:cancel, "category #{id} no longer exists"}

      category ->
        with {:ok, phrases} <- RNews.News.Writer.headline_keywords(category),
             {:ok, _count} <- RNews.Sites.put_headline_keywords(category, "en", phrases) do
          site = Repo.get!(Site, category.site_id)
          Enum.each(site.translation_locales, &TranslateHeadlineKeywords.enqueue(category, &1))
        else
          {:error, reason} -> RNews.LLM.job_error(reason)
        end
    end
  end
end
