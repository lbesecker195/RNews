defmodule RNews.Sites.HeadlineKeyword do
  @moduledoc """
  One search phrase shown above a category's headlines, in one language. A
  language's phrases are numbered from 0, in the same order in every
  language, so the phrase at one position in French translates the English
  one. See `RNews.Sites.headline_keyword/3`.
  """
  use Ecto.Schema

  schema "headline_keywords" do
    field :locale, :string
    field :position, :integer
    field :phrase, :string

    belongs_to :category, RNews.Sites.Category
  end
end
