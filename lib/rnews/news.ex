defmodule RNews.News do
  @moduledoc """
  Generated articles and their translations.
  """

  import Ecto.Query, warn: false

  alias RNews.Repo
  alias RNews.Locales
  alias RNews.News.{Article, ArticleLink, ArticleTag, ArticleTranslation, StoryRejection, Tag}
  alias RNews.Sites
  alias RNews.Sites.{Category, Site}

  @max_limit 50

  def max_limit, do: @max_limit

  ## Writing

  @doc """
  Saves a freshly written English article and queues its translations, its
  links to related articles and its tags.
  """
  def create_article(%Category{} = category, attrs) do
    result =
      %Article{site_id: category.site_id, category_id: category.id}
      |> Article.changeset(attrs)
      |> insert_article()

    with {:ok, article} <- result do
      site = Repo.get!(Site, category.site_id)
      RNews.Workers.TranslateArticles.enqueue(article, site.translation_locales)
      RNews.Workers.LinkArticle.enqueue(article)
      RNews.Workers.TagArticles.enqueue(site.id)
      Sites.broadcast_site(category.site_id, {:article_created, article})
      {:ok, article}
    end
  end

  defp insert_article(changeset) do
    with {:error, %{errors: [{:slug, _taken} | _]}} <- Repo.insert(changeset) do
      changeset |> Article.put_unique_slug() |> Repo.insert()
    end
  end

  @doc "Inserts or replaces the translation of `article` into `locale`."
  def put_translation(%Article{} = article, locale, attrs) do
    result =
      %ArticleTranslation{article_id: article.id}
      |> ArticleTranslation.changeset(Map.put(attrs, :locale, locale))
      |> Repo.insert(
        on_conflict: {:replace, [:title, :summary, :body, :updated_at]},
        conflict_target: [:article_id, :locale],
        returning: true
      )

    with {:ok, translation} <- result do
      Sites.broadcast_site(article.site_id, {:article_translated, article.id, locale})
      {:ok, translation}
    end
  end

  @doc "The ids of the site's articles without a translation into `locale`, newest first."
  def untranslated_ids(%Site{id: site_id}, locale) do
    translated = from(t in ArticleTranslation, where: t.locale == ^locale, select: t.article_id)

    from(a in Article,
      where: a.site_id == ^site_id and a.id not in subquery(translated),
      order_by: [desc: a.published_at, desc: a.id],
      select: a.id
    )
    |> Repo.all()
  end

  def count_site_articles(%Site{id: site_id}),
    do: Repo.aggregate(from(a in Article, where: a.site_id == ^site_id), :count)

  @doc """
  Marks the site's translations into `locale` as changed now. They get their
  pages when the language is switched on, so that is when the sitemap and
  `RNews.IndexNow` should count them as new.
  """
  def touch_translations(%Site{id: site_id}, locale) do
    from(t in ArticleTranslation,
      join: a in assoc(t, :article),
      where: a.site_id == ^site_id and t.locale == ^locale
    )
    |> Repo.update_all(set: [updated_at: DateTime.utc_now(:second)])
  end

  def get_article!(id), do: Repo.get!(Article, id)

  def delete_article(%Site{id: site_id}, id) do
    article = Repo.get_by!(Article, id: id, site_id: site_id)

    with {:ok, article} <- Repo.delete(article) do
      Sites.broadcast_site(site_id, {:article_deleted, article})
      {:ok, article}
    end
  end

  @doc """
  The Google News ids and headlines of the articles that the category's site has
  from within `days` days of `time`, so the generator does not cover the same
  story twice, in this section or another.
  """
  def recent_sources(%Category{site_id: site_id}, time \\ DateTime.utc_now(:second), days \\ 7) do
    from(a in Article,
      where: a.site_id == ^site_id,
      where: a.published_at >= ^DateTime.add(time, -days, :day),
      where: a.published_at <= ^DateTime.add(time, days, :day),
      select: %{google_news_id: a.google_news_id, source_title: a.source_title, title: a.title}
    )
    |> Repo.all()
  end

  @doc "Those of these Google News ids that the category's site has an article about, however old."
  def covered_ids(%Category{site_id: site_id}, google_news_ids) do
    from(a in Article,
      where: a.site_id == ^site_id and a.google_news_id in ^google_news_ids,
      select: a.google_news_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc """
  Remembers that `category` turned down a story, by every Google News item in
  it, so `rejected_ids/2` can skip it on later runs.
  """
  def record_rejection(%Category{id: category_id}, items, reason) do
    now = DateTime.utc_now(:second)

    rows =
      for item <- items,
          do: %{
            category_id: category_id,
            google_news_id: item.id,
            title: item.title,
            reason: String.slice(reason, 0, 1000),
            inserted_at: now
          }

    Repo.insert_all(StoryRejection, rows,
      on_conflict: {:replace, [:reason, :inserted_at]},
      conflict_target: [:category_id, :google_news_id]
    )

    :ok
  end

  @doc "Google News item ids the category turned down in the last `days` days."
  def rejected_ids(%Category{id: category_id}, days \\ 7) do
    since = DateTime.add(DateTime.utc_now(:second), -days, :day)

    from(r in StoryRejection,
      where: r.category_id == ^category_id and r.inserted_at >= ^since,
      select: r.google_news_id
    )
    |> Repo.all()
    |> MapSet.new()
  end

  @doc "Deletes rejections older than `days` days. Run by the scheduler."
  def prune_rejections(days \\ 7) do
    since = DateTime.add(DateTime.utc_now(:second), -days, :day)
    {count, _} = Repo.delete_all(from r in StoryRejection, where: r.inserted_at < ^since)
    count
  end

  ## Dashboard

  @doc "The latest articles of a site with the locales each is translated into."
  def list_site_articles(%Site{id: site_id}, opts \\ []) do
    limit = Keyword.get(opts, :limit, 30)

    from(a in Article,
      where: a.site_id == ^site_id,
      order_by: [desc: a.published_at, desc: a.id],
      limit: ^limit,
      preload: [
        :category,
        translations:
          ^from(t in ArticleTranslation, select: struct(t, [:id, :locale, :article_id]))
      ]
    )
    |> Repo.all()
  end

  ## Public site and API

  @doc """
  The most recent articles of a site, newest first, rendered in `locale`.

  Options: `:category` (a `Category` or nil for every category), `:tag` (a
  `RNews.News.Tag`), `:limit` (clamped to 1..#{@max_limit}), `:offset`, `:locale`, and `:translated_only` to
  leave out the articles without a translation into it, which are otherwise
  in English.
  """
  def list_recent(%Site{id: site_id}, opts \\ []) do
    locale = Keyword.get(opts, :locale, Locales.source())
    limit = opts |> Keyword.get(:limit, 10) |> clamp_limit()
    offset = max(Keyword.get(opts, :offset, 0), 0)

    query =
      from(a in Article,
        where: a.site_id == ^site_id,
        order_by: [desc: a.published_at, desc: a.id],
        limit: ^limit,
        offset: ^offset,
        preload: [:category]
      )

    query =
      case Keyword.get(opts, :category) do
        %Category{id: category_id} -> where(query, [a], a.category_id == ^category_id)
        nil -> query
      end

    query =
      case opts[:tag] do
        %Tag{id: tag_id} ->
          join(query, :inner, [a], at in ArticleTag,
            on: at.article_id == a.id and at.tag_id == ^tag_id
          )

        nil ->
          query
      end

    query = if opts[:translated_only], do: only_translated(query, locale), else: query

    query
    |> preload_translation(locale)
    |> Repo.all()
    |> Enum.map(&localize(&1, locale))
  end

  @doc "How many of the category's articles can be read in `locale`."
  def count_articles(%Category{id: id}, locale) do
    from(a in Article, where: a.category_id == ^id)
    |> only_translated(locale)
    |> Repo.aggregate(:count)
  end

  @doc """
  The months in which a category, or each category of a site, has articles that
  can be read in `locale`, newest first, as `%{category: slug, month: first day,
  updated_at: time}`.
  """
  def list_months(%Category{id: id}, locale),
    do: from(a in Article, as: :article, where: a.category_id == ^id) |> months(locale)

  def list_months(%Site{id: id}, locale),
    do: from(a in Article, as: :article, where: a.site_id == ^id) |> months(locale)

  defp months(query, locale) do
    query =
      from(a in query,
        join: c in assoc(a, :category),
        group_by: [c.slug, fragment("date_trunc('month', ?)::date", a.published_at)],
        order_by: [
          desc: fragment("date_trunc('month', ?)::date", a.published_at),
          asc: c.slug
        ],
        select: %{
          category: c.slug,
          month: type(fragment("date_trunc('month', ?)::date", a.published_at), :date),
          updated_at: max(a.updated_at)
        }
      )
      |> only_translated(locale)

    query =
      if locale == Locales.source(),
        do: query,
        else: select_merge(query, [translation: t], %{updated_at: max(t.updated_at)})

    Repo.all(query)
  end

  @doc "A category's articles of the month that starts on `first`, newest first, in `locale`."
  def list_month(%Category{} = category, locale, %Date{} = first) do
    category
    |> in_month(first)
    |> order_by([a], desc: a.published_at, desc: a.id)
    |> preload(:category)
    |> only_translated(locale)
    |> preload_translation(locale)
    |> Repo.all()
    |> Enum.map(&localize(&1, locale))
  end

  @doc "The languages in which a category has articles of the month that starts on `first`."
  def month_locales(%Category{} = category, %Date{} = first) do
    translated =
      from(a in in_month(category, first),
        join: t in ArticleTranslation,
        on: t.article_id == a.id,
        distinct: true,
        select: t.locale
      )

    [Locales.source() | Repo.all(translated)]
  end

  defp in_month(%Category{id: id}, first) do
    start = DateTime.new!(first, ~T[00:00:00])
    next = first |> Date.end_of_month() |> Date.add(1) |> DateTime.new!(~T[00:00:00])

    from a in Article,
      where: a.category_id == ^id and a.published_at >= ^start and a.published_at < ^next
  end

  @doc "The languages an article can be read in, English first."
  def article_locales(%Article{id: id}) do
    translations =
      Repo.all(from t in ArticleTranslation, where: t.article_id == ^id, select: t.locale)

    [Locales.source() | translations]
  end

  @doc "One published article by its slug, or the one it had before, rendered in `locale`, or nil."
  def get_public_article(%Site{id: site_id}, slug, locale) do
    from(a in Article,
      where: a.site_id == ^site_id and (a.slug == ^slug or a.old_slug == ^slug),
      order_by: [desc: a.slug == ^slug],
      limit: 1,
      preload: [:category]
    )
    |> preload_translation(locale)
    |> Repo.one()
    |> case do
      nil -> nil
      article -> localize(article, locale)
    end
  end

  @doc """
  The articles `article` could link to, in the language it is shown in, as
  `%{article: article, score: score}`, the most alike first (see
  `RNews.News.Links`). The articles have no body or facts.
  """
  def list_links(%Article{id: id, locale: locale}, limit \\ 60) do
    from(a in Article,
      join: l in ArticleLink,
      on: l.target_id == a.id,
      where: l.article_id == ^id,
      order_by: [desc: l.score, desc: a.id],
      limit: ^limit,
      preload: [:category],
      select: %{
        article: struct(a, [:id, :slug, :title, :summary, :published_at, :site_id, :category_id]),
        score: l.score
      }
    )
    |> only_translated(locale)
    |> with_translated_title(locale)
    |> Repo.all()
  end

  defp with_translated_title(query, locale) do
    if locale == Locales.source() do
      query
    else
      select_merge(query, [a, translation: t], %{
        article: %{
          struct(a, [:id, :slug, :published_at, :site_id, :category_id])
          | title: t.title,
            summary: t.summary,
            locale: t.locale
        }
      })
    end
  end

  @doc """
  The articles of a site that can be read in `locale`, newest first, for its
  sitemaps: what their address takes, and when that language's text changed.
  With a `since`, only those that changed then or later.
  """
  def list_for_sitemap(%Site{id: site_id}, locale, since \\ nil) do
    since = since || ~U[1970-01-01 00:00:00Z]

    query =
      from(a in Article,
        join: c in assoc(a, :category),
        where: a.site_id == ^site_id,
        order_by: [desc: a.published_at],
        limit: 45_000,
        select: %{
          slug: a.slug,
          category: %{slug: c.slug},
          published_at: a.published_at,
          updated_at: a.updated_at
        }
      )

    if locale == Locales.source() do
      query |> where([a], a.updated_at >= ^since) |> Repo.all()
    else
      query
      |> only_translated(locale)
      |> where([translation: t], t.updated_at >= ^since)
      |> select_merge([translation: t], %{updated_at: t.updated_at})
      |> Repo.all()
    end
  end

  @doc """
  The articles published since a time that can be read in `locale`, newest first,
  for its news sitemap: their address, time and headline.
  """
  def list_published_since(%Site{id: site_id}, locale, since) do
    from(a in Article,
      join: c in assoc(a, :category),
      where: a.site_id == ^site_id and a.published_at >= ^since,
      order_by: [desc: a.published_at, desc: a.id],
      select: %{
        slug: a.slug,
        title: a.title,
        category: %{slug: c.slug},
        published_at: a.published_at
      }
    )
    |> only_translated(locale)
    |> then(fn query ->
      if locale == Locales.source(),
        do: query,
        else: select_merge(query, [translation: t], %{title: t.title})
    end)
    |> Repo.all()
  end

  @doc """
  Swaps in the translated title, summary and body when one exists. Without a
  translation the English text is kept and `translated?` stays false.
  """
  def localize(%Article{} = article, locale) do
    article = %{article | english_title: article.english_title || article.title}

    translation =
      case article.translations do
        translations when is_list(translations) -> Enum.find(translations, &(&1.locale == locale))
        _ -> nil
      end

    case translation do
      %ArticleTranslation{} = t ->
        %{
          article
          | title: t.title,
            summary: t.summary,
            body: t.body,
            locale: locale,
            translated?: true
        }

      nil ->
        %{article | locale: Locales.source(), translated?: false}
    end
  end

  # Leaves out the articles that cannot be read in `locale`.
  defp only_translated(query, locale) do
    if locale == Locales.source() do
      query
    else
      join(query, :inner, [a], t in ArticleTranslation,
        on: t.article_id == a.id and t.locale == ^locale,
        as: :translation
      )
    end
  end

  defp preload_translation(query, locale) do
    if locale == Locales.source() do
      query
    else
      preload(query, translations: ^from(t in ArticleTranslation, where: t.locale == ^locale))
    end
  end

  defp clamp_limit(limit) when is_integer(limit), do: limit |> max(1) |> min(@max_limit)
  defp clamp_limit(_), do: 10
end
