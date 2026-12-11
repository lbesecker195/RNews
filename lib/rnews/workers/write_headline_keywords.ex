defmodule RNews.Workers.WriteHeadlineKeywords do
  @moduledoc """
  Writes the search phrases shown above a category's headlines, in every
  language. See `RNews.Sites.Category.headline_keyword/3`.
  """
  use Oban.Worker,
    queue: :translate,
    max_attempts: 5,
    unique: [period: 60, keys: [:category_id], states: [:available, :scheduled]]

  alias RNews.Sites.Category

  def enqueue(%Category{id: id}), do: %{category_id: id} |> new() |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"category_id" => id}}) do
    case RNews.Repo.get(Category, id) do
      nil ->
        {:cancel, "category #{id} no longer exists"}

      category ->
        with {:ok, keywords} <- RNews.News.Writer.headline_keywords(category),
             {:ok, _category} <- RNews.Sites.put_headline_keywords(category, keywords),
             do: :ok
    end
  end
end
