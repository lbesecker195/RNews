defmodule RNews.News.StoryRejection do
  @moduledoc """
  A Google News item a category turned down: its page could not be read, or
  Claude found it off-topic or not a full news report. The generator skips
  these for a week, so each run moves further down the list instead of
  retrying the same stories.
  """
  use Ecto.Schema

  schema "story_rejections" do
    field :google_news_id, :string
    field :title, :string
    field :reason, :string

    belongs_to :category, RNews.Sites.Category

    timestamps(type: :utc_datetime, updated_at: false)
  end
end
