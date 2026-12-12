defmodule RNews.News.Links do
  @moduledoc """
  Finds which of a site's articles should link to each other. It uses word
  statistics, not the Claude API, so it costs nothing.

  An article is about the words it repeats, or has in its headline. Two
  articles are related when they are about the same words, and a word counts
  for more the fewer of the site's articles use it (TF-IDF cosine similarity).
  `RNewsWeb.Site.Interlinks` then picks about ten of them and places the links
  in the article's text, in any language.
  """

  import Ecto.Query, warn: false

  alias RNews.Repo
  alias RNews.News.{Article, ArticleLink, Engagement}

  # More than fit in an article, because only some have a phrase in its text.
  @per_article 40
  @min_score 0.02
  # Enough to find related articles without reading a large archive each time.
  @compare_with 1500

  @doc """
  Links `article` and the articles most like it, in both directions, so older
  articles link to newer ones too. Safe to run again.
  """
  def refresh(%Article{id: id, site_id: site_id} = article) do
    others =
      site_id |> articles() |> where([a], a.id != ^id) |> limit(@compare_with) |> Repo.all()

    for({target_id, score} <- related(article, others), do: {id, target_id, score})
    |> save()
  end

  @doc """
  Links all of a site's articles anew, for when the way to find related ones
  changed.
  """
  def refresh_site(site_id) do
    index = site_id |> articles() |> Repo.all() |> index()

    links =
      for id <- Map.keys(index.vectors), {target_id, score} <- alike(id, index) do
        {id, target_id, score}
      end

    Repo.transact(
      fn ->
        ids = from(a in Article, where: a.site_id == ^site_id, select: a.id)
        Repo.delete_all(from l in ArticleLink, where: l.article_id in subquery(ids))
        {:ok, save(links)}
      end,
      timeout: :timer.minutes(5)
    )

    :ok
  end

  defp articles(site_id) do
    from a in Article,
      where: a.site_id == ^site_id,
      order_by: [desc: a.id],
      select: map(a, [:id, :title, :summary, :body])
  end

  defp save(links) do
    links
    |> Enum.flat_map(fn {one, other, score} -> [{{one, other}, score}, {{other, one}, score}] end)
    |> Map.new()
    |> Enum.map(fn {{from, to}, score} -> %{article_id: from, target_id: to, score: score} end)
    |> Enum.chunk_every(5000)
    |> Enum.each(
      &Repo.insert_all(ArticleLink, &1,
        on_conflict: {:replace, [:score]},
        conflict_target: [:article_id, :target_id]
      )
    )
  end

  @doc "Which of `others` are most like `article`, best first, as `{id, score}`."
  def related(article, others), do: alike(article.id, index([article | others]))

  # How much each article is about each word, so that the squares of an
  # article's weights add up to 1, and the same by word.
  defp index(articles) do
    used_by = articles |> Enum.flat_map(&used_words/1) |> Enum.frequencies()
    total = length(articles)

    vectors =
      Map.new(articles, fn article ->
        weights =
          for {word, n} <- word_counts(article),
              weight = (1 + :math.log(n)) * :math.log(total / used_by[word]),
              weight > 0,
              do: {word, weight}

        length = weights |> Enum.map(fn {_, weight} -> weight * weight end) |> Enum.sum()
        {article.id, for({word, weight} <- weights, do: {word, weight / :math.sqrt(length)})}
      end)

    by_word =
      for {id, words} <- vectors, {word, weight} <- words, reduce: %{} do
        by_word -> Map.update(by_word, word, [{id, weight}], &[{id, weight} | &1])
      end

    %{vectors: vectors, by_word: by_word}
  end

  defp alike(id, %{vectors: vectors, by_word: by_word}) do
    scores =
      for {word, weight} <- vectors[id], {other, n} <- by_word[word], other != id, reduce: %{} do
        scores -> Map.update(scores, other, weight * n, &(&1 + weight * n))
      end

    scores
    |> Enum.filter(fn {_id, score} -> score >= @min_score end)
    |> Enum.sort_by(fn {id, score} -> {-score, -id} end)
    |> Enum.take(@per_article)
    |> Enum.map(fn {id, score} -> {id, Float.round(score, 4)} end)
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
end
