defmodule RNews.Sites.Category do
  @moduledoc """
  A section of a news site, defined by one or more keywords and an optional
  description of what it covers.

  Every `interval_hours` the scheduler searches Google News for the keywords
  over the last `lookback_hours` and writes one new article, about the least
  engaging of the top 10 on-topic stories. Claude checks each article against
  the description (or, without one, the name and keywords) before using it.
  """
  use Ecto.Schema
  import Ecto.Changeset

  @lookback_options [1, 3, 6, 12, 24, 48, 72, 168]
  @interval_options [1, 2, 3, 6, 12, 24, 48, 168]
  @max_keywords 10

  schema "categories" do
    field :name, :string
    field :description, :string
    field :slug, :string
    field :keywords, {:array, :string}, default: []
    field :keywords_text, :string, virtual: true
    field :lookback_hours, :integer, default: 24
    field :interval_hours, :integer, default: 6
    field :enabled, :boolean, default: true
    field :position, :integer, default: 0
    field :name_translations, :map, default: %{}
    # Locale to a list of search phrases, shown above headlines.
    field :headline_keywords, :map, default: %{}
    field :next_run_at, :utc_datetime
    field :last_run_at, :utc_datetime
    field :last_status, :string
    field :last_error, :string

    belongs_to :site, RNews.Sites.Site

    timestamps(type: :utc_datetime)
  end

  def lookback_options, do: @lookback_options
  def interval_options, do: @interval_options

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
    |> cast_keywords()
    |> validate_keyword_count()
    |> validate_inclusion(:lookback_hours, @lookback_options)
    |> validate_inclusion(:interval_hours, @interval_options)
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

  @doc """
  The search phrase shown above an article's headline, such as "Best Science
  News of 2026". Articles take turns with the category's phrases, and `{year}`
  in one is the current year. Falls back to the category's name.
  """
  def headline_keyword(%__MODULE__{headline_keywords: keywords} = category, locale, article_id) do
    case keywords[locale] do
      [_ | _] = phrases ->
        phrases
        |> Enum.at(rem(article_id, length(phrases)))
        |> String.replace("{year}", Integer.to_string(Date.utc_today().year))

      _ ->
        localized_name(category, locale)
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
