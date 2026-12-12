defmodule RNews.News.Tag do
  @moduledoc """
  A lasting subject of a site's articles, such as "Bitcoin" or "NATO", with a
  page of its own. `name` is in English. See `RNews.News.Tags`.
  """
  use Ecto.Schema

  schema "tags" do
    field :name, :string
    field :slug, :string

    belongs_to :site, RNews.Sites.Site
    has_many :keywords, RNews.News.TagKeywords

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
