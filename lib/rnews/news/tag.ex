defmodule RNews.News.Tag do
  @moduledoc """
  A lasting subject of a site's articles, such as "Bitcoin" or "NATO", with a
  page of its own. `name` is in English. See `RNews.News.Tags`.

  `page_keyword` is the search that its page should rank for, such as "What
  Drives the Price of Bitcoin". The page's `slug` comes from it, and the
  addresses the page had before, in `old_slugs`, redirect.

  A `pinned` tag's English guide was written by hand (`RNews.News.Tags.pin/2`),
  and its page does not wait for articles.
  """
  use Ecto.Schema

  schema "tags" do
    field :name, :string
    field :slug, :string
    field :page_keyword, :string
    field :old_slugs, {:array, :string}, default: []
    field :pinned, :boolean, default: false

    belongs_to :site, RNews.Sites.Site
    has_many :keywords, RNews.News.TagKeywords

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
