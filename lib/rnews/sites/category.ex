defmodule RNews.Sites.Category do
  @moduledoc """
  A section of a news site, defined by one or more keywords and an optional
  description of what it covers.

  Every `interval_hours` the scheduler searches Google News for the keywords
  over the last `lookback_hours` and writes one new article, about the least
  engaging of the top 10 on-topic stories. Claude checks each article against
  the description (or, without one, the name and keywords) before using it.

  A category keeps the slugs it had before (`old_slugs`, newest first), so its
  earlier pages can redirect to the current one.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @lookback_options [1, 3, 6, 12, 24, 48, 72, 168]
  @interval_options [1, 2, 3, 6, 12, 24, 48, 168]
  # The most words an article may have. All have at least the first, and more
  # only if the story has the facts for it (RNews.News.Writer). More than the
  # first needs the Enterprise plan (RNews.Billing).
  @article_words_options [500, 750, 1_000, 1_200]
  @max_keywords 10

  schema "categories" do
    field :name, :string
    field :description, :string
    field :slug, :string
    field :old_slugs, {:array, :string}, default: []
    field :keywords, {:array, :string}, default: []
    field :keywords_text, :string, virtual: true
    field :lookback_hours, :integer, default: 24
    field :interval_hours, :integer, default: 6
    field :article_words, :integer, default: 500
    field :enabled, :boolean, default: true
    field :position, :integer, default: 0
    field :name_translations, :map, default: %{}
    field :next_run_at, :utc_datetime
    field :last_run_at, :utc_datetime
    field :last_status, :string
    field :last_error, :string

    belongs_to :site, RNews.Sites.Site

    timestamps(type: :utc_datetime)
  end

  def lookback_options, do: @lookback_options
  def interval_options, do: @interval_options
  def article_words_options, do: @article_words_options

  @doc false
  def changeset(category, attrs) do
    category
    |> cast(attrs, [
      :name,
      :description,
      :slug,
      :keywords_text,
      :lookback_hours,
      :interval_hours,
      :article_words,
      :enabled,
      :position
    ])
    |> validate_required([:name])
    |> validate_length(:name, max: 60)
    |> update_change(:description, &blank_to_nil/1)
    |> validate_length(:description, max: 300)
    |> put_default_slug()
    |> update_change(:slug, &RNews.Slug.slugify(&1, 60))
    |> validate_required([:slug])
    |> unique_constraint(:slug, name: :categories_site_id_slug_index)
    |> keep_old_slug()
    |> cast_keywords()
    |> validate_keyword_count()
    |> validate_inclusion(:lookback_hours, @lookback_options)
    |> validate_inclusion(:interval_hours, @interval_options)
    |> validate_inclusion(:article_words, @article_words_options)
  end

  @doc "The keywords as editable text, comma separated."
  def keywords_text(%__MODULE__{keywords: keywords}), do: Enum.join(keywords || [], ", ")

  @doc "The category name in `locale`, falling back to the English name."
  def localized_name(%__MODULE__{name: name, name_translations: translations}, locale) do
    case translations do
      %{^locale => translated} when is_binary(translated) and translated != "" -> translated
      _ -> name
    end
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(text) do
    case String.trim(text) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp put_default_slug(changeset) do
    case {get_field(changeset, :slug), get_change(changeset, :name)} do
      {slug, name} when slug in [nil, ""] and is_binary(name) ->
        put_change(changeset, :slug, name)

      _ ->
        changeset
    end
  end

  defp keep_old_slug(%{data: %{id: id, slug: old}} = changeset) when not is_nil(id) do
    case get_change(changeset, :slug) do
      new when is_binary(new) and new != old ->
        put_change(changeset, :old_slugs, Enum.uniq([old | changeset.data.old_slugs]) -- [new])

      _ ->
        changeset
    end
  end

  defp keep_old_slug(changeset), do: changeset

  defp validate_keyword_count(changeset) do
    count = length(get_field(changeset, :keywords) || [])

    if count in 1..@max_keywords do
      changeset
    else
      add_error(
        changeset,
        :keywords_text,
        "add 1 to #{@max_keywords} keywords, separated by commas"
      )
    end
  end

  defp cast_keywords(changeset) do
    case fetch_change(changeset, :keywords_text) do
      {:ok, text} ->
        keywords =
          (text || "")
          |> String.split(~r/[,\n]/)
          |> Enum.map(&(&1 |> String.trim() |> String.replace(~r/\s+/, " ")))
          |> Enum.reject(&(&1 == ""))
          |> Enum.uniq_by(&String.downcase/1)

        if Enum.any?(keywords, &(String.length(&1) > 80)) do
          add_error(changeset, :keywords_text, "each keyword must be 80 characters or fewer")
        else
          put_change(changeset, :keywords, keywords)
        end

      :error ->
        changeset
    end
  end
end
