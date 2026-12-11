defmodule RNews.News.ArticleLink do
  @moduledoc """
  A link from one article to a related one. `terms` are the words the two
  share, rarest first. See `RNews.News.Links`.
  """
  use Ecto.Schema

  @primary_key false
  schema "article_links" do
    belongs_to :article, RNews.News.Article, primary_key: true
    belongs_to :target, RNews.News.Article, primary_key: true
    field :score, :float
    field :terms, {:array, :string}, default: []
  end
end
