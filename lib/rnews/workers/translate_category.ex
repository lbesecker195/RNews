defmodule RNews.Workers.TranslateCategory do
  @moduledoc """
  Translates a category's name for the menu of every language edition. Waits
  while the API is out of credit.
  """
  use Oban.Worker,
    queue: :translate,
    max_attempts: 5,
    unique: [period: 60, keys: [:category_id, :name]]

  alias RNews.Sites.Category

  def enqueue(%Category{id: id, name: name}) do
    %{category_id: id, name: name} |> new() |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"category_id" => id}}) do
    case RNews.Repo.get(Category, id) do
      nil ->
        {:cancel, "category #{id} no longer exists"}

      category ->
        with {:ok, names} <-
               RNews.News.Writer.translate_category_name(category.name, category.keywords) do
          RNews.Sites.put_category_translations(%{category | name_translations: %{}}, names)
          :ok
        else
          {:error, reason} -> RNews.LLM.job_error(reason)
        end
    end
  end
end
