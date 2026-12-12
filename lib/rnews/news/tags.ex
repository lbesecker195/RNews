defmodule RNews.News.Tags do
  @moduledoc """
  A site's tags: the lasting subjects of its articles, such as "Bitcoin" or
  "NATO", each with a page of its stories.

  `RNews.Workers.TagArticles` gives every article 5 to 10 tags, choosing from
  those the site has before adding new ones. A tag gets its page once it has
  three articles, when `RNews.Workers.WriteTagKeywords` writes its name and
  50 search phrases in each of the site's languages. Links to the page use a
  phrase instead of the tag's name (`link_text/2`).
  """

  import Ecto.Query, warn: false

  alias RNews.{Locales, Repo, Slug}
  alias RNews.News.{Article, ArticleTag, ArticleTranslation, Phrase, Tag, TagKeywords}
  alias RNews.Sites.Site

  # A page with fewer articles would have little to read.
  @min_articles 3

  ## Tagging

  @doc "The site's newest articles that have not been given tags yet."
  def list_untagged(site_id, limit) do
    from(a in Article,
      where: a.site_id == ^site_id and is_nil(a.tagged_at),
      order_by: [desc: a.published_at, desc: a.id],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc "The names of a site's tags with how many articles each has, most used first."
  def list_names(site_id, limit) do
    from(t in Tag,
      left_join: at in ArticleTag,
      on: at.tag_id == t.id,
      where: t.site_id == ^site_id,
      group_by: t.id,
      order_by: [desc: count(at.article_id), asc: t.name],
      limit: ^limit,
      select: {t.name, count(at.article_id)}
    )
    |> Repo.all()
  end

  @doc """
  Gives an article the tags with these names, adding those the site does not
  have. Names that differ only in capitals, punctuation or a plural are the
  same tag. With no names, the article is only marked as done.
  """
  def put_tags(%Article{id: id, site_id: site_id}, names) do
    Repo.transaction(fn ->
      tags = Repo.all(from t in Tag, where: t.site_id == ^site_id, select: {t.name, t.id})
      ids = Map.new(tags, fn {name, id} -> {key(name), id} end)

      rows =
        names
        |> Enum.uniq_by(&key/1)
        |> Enum.map(&(ids[key(&1)] || insert_tag(site_id, &1)))
        |> Enum.uniq()
        |> Enum.with_index(&%{article_id: id, tag_id: &1, position: &2})

      Repo.delete_all(from at in ArticleTag, where: at.article_id == ^id)
      Repo.insert_all(ArticleTag, rows)

      # Not through a changeset, which would also change the article's
      # updated_at, and send all its pages to search engines again.
      Repo.update_all(from(a in Article, where: a.id == ^id),
        set: [tagged_at: DateTime.utc_now(:second)]
      )
    end)
  end

  defp insert_tag(site_id, name) do
    Repo.insert!(%Tag{site_id: site_id, name: name, slug: slug(name)},
      on_conflict: {:replace, [:slug]},
      conflict_target: [:site_id, :slug],
      returning: [:id]
    ).id
  end

  defp slug(name), do: name |> String.replace(~r/[.'’]/u, "") |> Slug.slugify(60)

  # "Interest Rates" and "interest rate" have the same one.
  defp key(name) do
    name
    |> slug()
    |> String.replace(~r/ies(?=-|$)/, "y")
    |> String.replace(~r/(?<=[a-z]{2}[^su\W])s(?=-|$)/, "")
  end

  ## Search phrases

  @doc """
  The tags ready for a page that lack a name and phrases in a language of
  their site, as `{tag, locale}`, at most `limit`.
  """
  def list_without_keywords(limit) do
    tags =
      from(t in Tag,
        as: :tag,
        join: s in assoc(t, :site),
        where: exists(enough_articles()),
        order_by: t.id,
        preload: [
          site: s,
          keywords: ^from(k in TagKeywords, select: struct(k, [:tag_id, :locale]))
        ]
      )
      |> Repo.all()

    for(
      tag <- tags,
      done = Enum.map(tag.keywords, & &1.locale),
      locale <- RNews.Sites.locales(tag.site) -- done,
      do: {tag, locale}
    )
    |> Enum.take(limit)
  end

  @doc "The latest English headlines of each of these tags, by tag id."
  def headlines(tag_ids, count \\ 6) do
    latest =
      from(at in ArticleTag,
        join: a in Article,
        on: a.id == at.article_id,
        where: at.tag_id in ^tag_ids,
        windows: [tag: [partition_by: at.tag_id, order_by: [desc: a.published_at, desc: a.id]]],
        select: %{tag_id: at.tag_id, title: a.title, nth: over(row_number(), :tag)}
      )

    from(l in subquery(latest), where: l.nth <= ^count, order_by: l.nth)
    |> Repo.all()
    |> Enum.group_by(& &1.tag_id, & &1.title)
  end

  def put_keywords(tag_id, locale, %{name: name, phrases: phrases}) do
    Repo.insert!(%TagKeywords{tag_id: tag_id, locale: locale, name: name, phrases: phrases},
      on_conflict: {:replace, [:name, :phrases, :updated_at]},
      conflict_target: [:tag_id, :locale]
    )
  end

  @doc """
  The text of a link to a tag on the page at `path`: one of its phrases. The
  path picks it, so a page always has the same one, and the pages that link to
  the tag spread over all of them.
  """
  def link_text(%{name: name, phrases: []}, _path), do: name

  def link_text(%{slug: slug, phrases: phrases}, path) do
    phrases |> Enum.at(:erlang.phash2({path, slug}, length(phrases))) |> Phrase.show()
  end

  ## Pages

  @doc "The article's tags that have a page in `locale`, as `%{slug:, name:, phrases:}`."
  def list_for_article(%Article{id: id}, locale) do
    from([k, tag: t] in with_page(),
      join: at in ArticleTag,
      on: at.tag_id == t.id,
      where: k.locale == ^locale and at.article_id == ^id,
      order_by: at.position,
      select: %{slug: t.slug, name: k.name, phrases: k.phrases}
    )
    |> Repo.all()
  end

  @doc """
  The tags of a site that have a page in `locale`, as `%{slug:, updated_at:}`.
  With a `since`, only those that got it then or later.
  """
  def list_for_sitemap(%Site{id: site_id}, locale, since \\ nil) do
    since = since || ~U[1970-01-01 00:00:00Z]

    from([k, tag: t] in with_page(),
      where: t.site_id == ^site_id and k.locale == ^locale and k.updated_at >= ^since,
      order_by: t.slug,
      select: %{slug: t.slug, updated_at: k.updated_at}
    )
    |> Repo.all()
  end

  def get_tag(%Site{id: site_id}, slug), do: Repo.get_by(Tag, site_id: site_id, slug: slug)

  @doc "The tag's name in each language it has a page in."
  def names(%Tag{id: id}) do
    from(k in with_page(), where: k.tag_id == ^id, select: {k.locale, k.name})
    |> Repo.all()
    |> Map.new()
  end

  # The names and phrases of tags in the languages where they have a page.
  defp with_page do
    source = Locales.source()

    translated =
      from(at in enough_articles(),
        join: t in ArticleTranslation,
        on: t.article_id == at.article_id and t.locale == parent_as(:keywords).locale
      )

    from(k in TagKeywords,
      as: :keywords,
      join: t in assoc(k, :tag),
      as: :tag,
      where:
        (k.locale == ^source and exists(enough_articles())) or
          (k.locale != ^source and exists(translated))
    )
  end

  # For `exists/1`: finds a row when the tag has enough articles.
  defp enough_articles do
    from(at in ArticleTag,
      where: at.tag_id == parent_as(:tag).id,
      offset: ^(@min_articles - 1),
      limit: 1,
      select: 1
    )
  end
end
