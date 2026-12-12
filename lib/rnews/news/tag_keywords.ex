defmodule RNews.News.TagKeywords do
  @moduledoc """
  A tag in one language: its name, and the long-tail search phrases that links
  to its page use instead. `{year}` in a phrase is the current year.
  """
  use Ecto.Schema

  @primary_key false
  schema "tag_keywords" do
    belongs_to :tag, RNews.News.Tag, primary_key: true
    field :locale, :string, primary_key: true
    field :name, :string
    field :phrases, {:array, :string}

    timestamps(type: :utc_datetime, inserted_at: false)
  end
end
