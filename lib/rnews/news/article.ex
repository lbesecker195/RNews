defmodule RNews.News.Article do
  @moduledoc """
  An original article written from the facts of one Google News story.

  `title`, `summary` and `body` hold the English text. Translations live in
  `RNews.News.ArticleTranslation`. `facts` keeps the fact list the article was
  written from, so the dashboard can show where every sentence came from.
  """
  use Ecto.Schema
  import Ecto.Changeset

  schema "articles" do
    field :slug, :string
    # Its slug until December 2026, which redirects.
    field :old_slug, :string
    field :title, :string
    field :summary, :string
    field :body, :string
    field :word_count, :integer, default: 0
    field :facts, {:array, :string}, default: []
    field :source_url, :string
    field :source_title, :string
    field :source_name, :string
    field :source_published_at, :utc_datetime
    field :google_news_id, :string
    field :coverage_count, :integer, default: 1
    field :engagement_score, :float, default: 0.0
    field :published_at, :utc_datetime
    # When it was given its tags (see RNews.News.Tags).
    field :tagged_at, :utc_datetime

    # Set by RNews.News.localize/2; never stored.
    field :locale, :string, virtual: true, default: "en"
    field :translated?, :boolean, virtual: true, default: false
    field :english_title, :string, virtual: true

    belongs_to :site, RNews.Sites.Site
    belongs_to :category, RNews.Sites.Category
    has_many :translations, RNews.News.ArticleTranslation

    timestamps(type: :utc_datetime)
  end

  @fields [
    :title,
    :summary,
    :body,
    :facts,
    :source_url,
    :source_title,
    :source_name,
    :source_published_at,
    :google_news_id,
    :coverage_count,
    :engagement_score,
    :published_at
  ]

  @doc false
  def changeset(article, attrs) do
    article
    |> cast(attrs, @fields)
    |> validate_required([:title, :summary, :body, :published_at])
    |> put_word_count()
    |> put_slug()
    |> unique_constraint(:slug, name: :articles_site_id_slug_index)
    |> unique_constraint(:google_news_id, name: :articles_category_id_google_news_id_index)
  end

  @doc "Adds a random ending to the slug, for when another article has the same headline."
  def put_unique_slug(changeset) do
    update_change(changeset, :slug, &"#{&1}-#{random()}")
  end

  @doc "The body split into paragraphs."
  def paragraphs(%{body: body}) when is_binary(body) do
    body |> String.split(~r/\n\s*\n/, trim: true) |> Enum.map(&String.trim/1)
  end

  def paragraphs(_), do: []

  defp put_word_count(changeset) do
    case get_change(changeset, :body) do
      nil -> changeset
      body -> put_change(changeset, :word_count, length(String.split(body, ~r/\s+/, trim: true)))
    end
  end

  defp put_slug(changeset) do
    case {get_field(changeset, :slug), get_change(changeset, :title)} do
      {nil, title} when is_binary(title) ->
        slug = RNews.Slug.slugify(title, 80)
        put_change(changeset, :slug, if(slug == "", do: random(), else: slug))

      _ ->
        changeset
    end
  end

  defp random, do: :crypto.strong_rand_bytes(4) |> Base.encode32(case: :lower, padding: false)
end
