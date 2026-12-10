defmodule RNews.News.ArticleTranslation do
  @moduledoc "One article rendered in one of the translation locales."
  use Ecto.Schema
  import Ecto.Changeset

  schema "article_translations" do
    field :locale, :string
    field :title, :string
    field :summary, :string
    field :body, :string

    belongs_to :article, RNews.News.Article

    timestamps(type: :utc_datetime)
  end

  @doc false
  def changeset(translation, attrs) do
    translation
    |> cast(attrs, [:locale, :title, :summary, :body])
    |> validate_required([:locale, :title, :summary, :body])
    |> validate_inclusion(:locale, RNews.Locales.translations())
    |> unique_constraint([:article_id, :locale])
  end
end
