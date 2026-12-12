defmodule RNews.News.TagGuide do
  @moduledoc """
  The guide on a tag's page in one language, of about 2,000 words. In `body`,
  blank lines separate the paragraphs, and headings start with `## `.

  `names` is what texts in this language call the tag
  (`RNews.News.TagNames`), so that articles can link to the guide where they
  mention it. Without a `body` the guide is still to be written, after `tries`
  that failed.
  """
  use Ecto.Schema

  @primary_key false
  schema "tag_guides" do
    belongs_to :tag, RNews.News.Tag, primary_key: true
    field :locale, :string, primary_key: true
    field :title, :string
    field :summary, :string
    field :body, :string
    field :names, {:array, :string}, default: []
    field :tries, :integer, default: 0

    timestamps(type: :utc_datetime)
  end
end
