defmodule RNews.Workers.GenerateArticle do
  @moduledoc "Writes one new article for a category. See `RNews.News.Generator`."
  use Oban.Worker,
    queue: :generate,
    max_attempts: 3,
    unique: [period: 900, keys: [:category_id], states: :incomplete]

  require Logger

  alias RNews.Repo
  alias RNews.Sites
  alias RNews.Sites.Category

  def enqueue(%Category{id: id}) do
    %{category_id: id} |> new() |> Oban.insert()
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"category_id" => id}, attempt: attempt, max_attempts: max}) do
    case Repo.get(Category, id) do
      nil ->
        {:cancel, "category #{id} no longer exists"}

      category ->
        # Checked again here: a subscription can end between the scheduler
        # claiming a section and this job running.
        if RNews.Billing.publishing?(RNews.Billing.owner(category)) do
          generate(category, attempt, max)
        else
          Sites.record_run(category, :paused, "Paused: the account has no active subscription.")
          :ok
        end
    end
  end

  defp generate(category, attempt, max) do
    Sites.broadcast_site(category.site_id, {:generation_started, category.id})

    case RNews.News.Generator.run(category) do
      {:ok, article} ->
        Sites.record_run(category, :ok)
        Logger.info("Wrote article #{article.id} for category #{category.id}")
        :ok

      {:skip, reason} ->
        Sites.record_run(category, :skipped, reason)
        :ok

      {:error, %Ecto.Changeset{} = changeset} ->
        reason = "could not save the article: #{inspect(changeset.errors)}"
        Sites.record_run(category, :error, reason)
        {:error, reason}

      {:error, reason} ->
        reason = to_string(reason)
        status = if attempt < max, do: :retrying, else: :error
        Sites.record_run(category, status, reason)
        {:error, reason}
    end
  end

  @impl Oban.Worker
  def timeout(_job), do: :timer.minutes(15)
end
