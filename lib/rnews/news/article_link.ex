defmodule RNews.News.ArticleLink do
  @moduledoc """
  A link from one article to a related one. `score` is how alike the two are,
  from 0 to 1. See `RNews.News.Links`.

  The table also has a `terms` column, which nothing uses anymore.
  """
  use Ecto.Schema

  @primary_key false
  schema "article_links" do
    belongs_to :article, RNews.News.Article, primary_key: true
    belongs_to :target, RNews.News.Article, primary_key: true
    field :score, :float
  end
end
