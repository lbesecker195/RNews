defmodule RNews.News.Links do
  @moduledoc """
  Finds which of a site's articles should link to each other. It uses word
  statistics, not the Claude API, so it costs nothing.

  An article is about the words it repeats, or has in its headline. Two
  articles are related when they are about the same words, and a word counts
  for more the fewer of the site's articles use it (TF-IDF cosine similarity).
  `RNewsWeb.Site.Interlinks` then places the links in an article's text, in
  any language.
  """

  import Ecto.Query, warn: false

  alias RNews.Repo
  alias RNews.News.{Article, ArticleLink, Engagement}

  @per_article 6
  @min_score 0.02
  # How alike two articles must be for a word they share to be worth a link in
  # the text. A name, such as HubSpot, needs less than a word like "framework".
  @word_score 0.15
  @name_score 0.05
  @never_terms ~w(january february march april may june july august september
                  october november december monday tuesday wednesday thursday
                  friday saturday sunday ceo cfo coo cto)
  @terms 6
  # Enough to find related articles without reading a large archive each time.
  @compare_with 1500
  # A word is rare when at most this many articles, or this share, use it.
  @rare_at_least 6
  @rare_share 0.03

  @doc """
  Links `article` and the articles most like it, in both directions, so older
  articles link to newer ones too. Safe to run again.
  """
  def refresh(%Article{id: id, site_id: site_id} = article) do
    others =
      from(a in Article,
        where: a.site_id == ^site_id and a.id != ^id,
        order_by: [desc: a.id],
        limit: @compare_with,
        select: map(a, [:id, :title, :summary, :body])
      )
      |> Repo.all()

    rows =
      for {target_id, score, terms} <- related(article, others),
          {from, to} <- [{id, target_id}, {target_id, id}],
          do: %{article_id: from, target_id: to, score: score, terms: terms}

    Repo.insert_all(ArticleLink, rows,
      on_conflict: {:replace, [:score, :terms]},
      conflict_target: [:article_id, :target_id]
    )

    :ok
  end

  @doc """
  Which of `others` are most like `article`, best first, as
  `{id, score, terms}`. `terms` are the rare words they share, strongest
  first. When the two are only a little alike they are just the names, and
  when they are hardly alike there are none.
  """
  def related(article, others) do
    articles = [article | others]
    texts = Map.new(articles, &{&1.id, &1})
    counts = Map.new(articles, &{&1.id, word_counts(&1)})
    used_by = articles |> Enum.flat_map(&used_words/1) |> Enum.frequencies()
    total = length(articles)
    rare = max(@rare_at_least, total * @rare_share)

    vectors =
      Map.new(counts, fn {id, words} ->
        {id,
         Map.new(words, fn {word, n} ->
           {word, (1 + :math.log(n)) * :math.log(total / used_by[word])}
         end)}
      end)

    {own, vectors} = Map.pop!(vectors, article.id)
    own_length = length_of(own)

    vectors
    |> Enum.map(fn {id, other} ->
      shared = for {word, weight} <- own, n = other[word], do: {word, weight * n}
      scale = own_length * length_of(other)
      sum = shared |> Enum.map(&elem(&1, 1)) |> Enum.sum()
      {id, if(scale > 0, do: sum / scale, else: 0.0), shared}
    end)
    |> Enum.filter(fn {_id, score, _shared} -> score >= @min_score end)
    |> Enum.sort_by(fn {id, score, _shared} -> {-score, -id} end)
    |> Enum.take(@per_article)
    |> Enum.map(fn {id, score, shared} ->
      terms =
        for {word, _weight} <- Enum.sort_by(shared, fn {word, n} -> {-n, word} end),
            used_by[word] <= rare,
            do: word

      {id, Float.round(score, 4),
       terms |> worth_a_link(score, article, texts[id]) |> Enum.take(@terms)}
    end)
  end

  defp worth_a_link(terms, score, article, other) do
    terms = Enum.reject(terms, &(&1 in @never_terms or &1 =~ ~r/^\d+$/))

    cond do
      score >= @word_score ->
        terms

      score >= @name_score ->
        plain = MapSet.union(lowercase_words(article), lowercase_words(other))
        Enum.reject(terms, &MapSet.member?(plain, &1))

      true ->
        []
    end
  end

  # A word that is ever written in lowercase is not a name.
  defp lowercase_words(article) do
    ~r/(?<![\p{L}\p{N}])\p{Ll}[\p{L}\p{N}]*/u
    |> Regex.scan("#{article.title} #{article.summary} #{article.body}")
    |> MapSet.new(fn [word] -> String.downcase(word) end)
  end

  # The words an article is about, and how often it uses them. The headline
  # and summary count extra. A word used only once in the text does not count.
  defp word_counts(article) do
    [{article.title, 3}, {article.summary, 2}, {article.body, 1}]
    |> Enum.flat_map(fn {text, times} ->
      text |> Engagement.tokens() |> List.duplicate(times) |> List.flatten()
    end)
    |> Enum.frequencies()
    |> Map.reject(fn {_word, n} -> n < 2 end)
  end

  defp used_words(article) do
    "#{article.title} #{article.summary} #{article.body}"
    |> Engagement.tokens()
    |> Enum.uniq()
  end

  defp length_of(vector) do
    vector |> Map.values() |> Enum.map(&(&1 * &1)) |> Enum.sum() |> :math.sqrt()
  end
end
