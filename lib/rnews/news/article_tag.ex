defmodule RNews.News.ArticleTag do
  @moduledoc "One tag of one article. Position 0 says most about it."
  use Ecto.Schema

  @primary_key false
  schema "article_tags" do
    belongs_to :article, RNews.News.Article, primary_key: true
    belongs_to :tag, RNews.News.Tag, primary_key: true
    field :position, :integer
  end
end
