defmodule RNews.Workers.LinkArticle do
  @moduledoc "Links an article to related ones on its site. See `RNews.News.Links`."
  use Oban.Worker, queue: :default, max_attempts: 5

  alias RNews.News.{Article, Links}

  def enqueue(%Article{id: id}), do: %{article_id: id} |> new() |> Oban.insert()

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"article_id" => id}}) do
    case RNews.Repo.get(Article, id) do
      nil -> {:cancel, "article #{id} no longer exists"}
      article -> Links.refresh(article)
    end
  end
end
