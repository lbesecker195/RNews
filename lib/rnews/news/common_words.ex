defmodule RNews.News.CommonWords do
  @moduledoc """
  What a site's articles show about how a language is written: the words that
  many articles use, and so say little about any of them, and the pairs of
  words that belong together, such as "Supreme Court".

  `RNewsWeb.Site.Interlinks` uses it to link natural phrases in any language.
  It is counted once a week and saved (`RNews.Workers.CountCommonWords`), so
  an article's links do not change between two requests.
  """
  use Ecto.Schema

  import Ecto.Query, only: [from: 2, select: 3]

  alias RNews.News.{Article, ArticleTranslation, Words}
  alias RNews.Repo
  alias RNews.Sites.{HostCache, Site}

  @primary_key false
  schema "common_words" do
    belongs_to :site, Site, primary_key: true
    field :locale, :string, primary_key: true
    # The commonest first.
    field :words, {:array, :string}
    field :pairs, {:array, :string}
    timestamps(type: :utc_datetime, inserted_at: false)
  end

  # Newest articles to count.
  @sample 400
  # A word is common when this share of them use it, and at least a few do.
  @share 0.08
  @at_least 6
  @most_words 500
  # A pair belongs together when its words are mostly used in it.
  @pair_at_least 5
  @pair_share 0.03
  @most_pairs 4000

  @doc """
  The common words of a site in a language, as
  `%{words: %{word => place}, pairs: pairs}`, where the commonest word has
  place 0. Until they are counted it has another site's, or none: counting takes
  seconds, too long for a page.
  """
  def get(site_id, locale) do
    HostCache.fetch({__MODULE__, site_id, locale}, fn ->
      %{words: words, pairs: pairs} = saved(site_id, locale) || %{words: [], pairs: []}
      %{words: words |> Enum.with_index() |> Map.new(), pairs: MapSet.new(pairs)}
    end)
  end

  defp saved(site_id, locale) do
    Repo.one(
      from w in __MODULE__,
        where: w.locale == ^locale,
        order_by: [desc: w.site_id == ^site_id, asc: w.site_id],
        limit: 1
    )
  end

  @doc "Counts the common words of a site in a language, and saves them."
  def refresh(site_id, locale) do
    {words, pairs} = site_id |> sample(locale) |> count()

    Repo.insert!(%__MODULE__{site_id: site_id, locale: locale, words: words, pairs: pairs},
      on_conflict: {:replace, [:words, :pairs, :updated_at]},
      conflict_target: [:site_id, :locale]
    )
  end

  # The site's own articles, filled up with other sites' when it is new.
  defp sample(site_id, locale) do
    from(a in Article,
      order_by: [desc: a.site_id == ^site_id, desc: a.id],
      limit: @sample
    )
    |> texts(locale)
    |> Repo.all()
  end

  defp texts(query, "en"),
    do: select(query, [a], fragment("concat_ws(E'\\n', ?, ?, ?)", a.title, a.summary, a.body))

  defp texts(query, locale) do
    from a in query,
      join: t in ArticleTranslation,
      on: t.article_id == a.id and t.locale == ^locale,
      select: fragment("concat_ws(E'\\n', ?, ?, ?)", t.title, t.summary, t.body)
  end

  @doc false
  def count(texts) do
    least = max(@at_least, length(texts) * @share)
    words = texts |> Enum.flat_map(&Enum.uniq(tokens(&1))) |> Enum.frequencies()

    common =
      words
      |> Enum.filter(fn {_word, n} -> n >= least end)
      |> Enum.sort_by(fn {word, n} -> {-n, word} end)
      |> Enum.take(@most_words)
      |> Enum.map(&elem(&1, 0))

    {common, pairs(texts)}
  end

  defp tokens(text), do: Enum.map(Words.words(text), & &1.word) ++ Words.han_parts(text, 2..4)

  defp pairs(texts) do
    pairs = texts |> Enum.flat_map(&Words.pairs/1) |> Enum.frequencies()
    {first, last} = {used(pairs, &first/1), used(pairs, &last/1)}

    pairs
    |> Enum.filter(fn {_pair, n} -> n >= @pair_at_least end)
    |> Enum.map(fn {pair, n} -> {pair, n * n / (first[first(pair)] * last[last(pair)])} end)
    |> Enum.filter(fn {_pair, share} -> share >= @pair_share end)
    |> Enum.sort_by(fn {pair, share} -> {-share, pair} end)
    |> Enum.take(@most_pairs)
    |> Enum.map(&elem(&1, 0))
  end

  defp used(pairs, part) do
    Enum.reduce(pairs, %{}, fn {pair, n}, used -> Map.update(used, part.(pair), n, &(&1 + n)) end)
  end

  defp first(pair), do: pair |> split() |> hd()
  defp last(pair), do: pair |> split() |> List.last()

  defp split(pair),
    do: if(pair =~ " ", do: String.split(pair, " "), else: String.graphemes(pair))
end
