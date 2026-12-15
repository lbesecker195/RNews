defmodule RNews.News.Tags do
  @moduledoc """
  A site's tags: the lasting subjects of its articles, such as "Bitcoin" or
  "NATO", each with a page of its stories.

  `RNews.Workers.TagArticles` gives every article 5 to 10 tags, choosing from
  those the site has before adding new ones. A tag gets its page once it has
  three articles:

    * `RNews.Workers.WriteTagKeywords` writes its name and 50 search phrases in
      each of the site's languages. The links to the page that are below an
      article use a phrase instead of the tag's name (`link_text/2`).
    * `RNews.Workers.WriteTagGuides` chooses the page's keyword, which names its
      address, and writes the guide that the page starts with. Articles link to
      it where their text mentions the tag.

  A guide written by hand is given with `pin/2`. Its tag has a page in English
  at once, and in another language once the guide is translated into it.
  """

  import Ecto.Query, warn: false

  alias RNews.{Locales, Repo, Slug}

  alias RNews.News.{
    Article,
    ArticleTag,
    ArticleTranslation,
    Phrase,
    Tag,
    TagGuide,
    TagKeywords,
    TagNames
  }

  alias RNews.Sites.{Category, Site}

  # A page with fewer articles would have little to read.
  @min_articles 3

  # A tag's page is at `/<slug>`, where these lead elsewhere.
  @reserved Locales.all() ++ ~w(api article assets category fonts images sitemaps tag)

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

  @doc """
  The names of a site's tags with how many articles each has: pinned ones
  first, then the most used.
  """
  def list_names(site_id, limit) do
    from(t in Tag,
      left_join: at in ArticleTag,
      on: at.tag_id == t.id,
      where: t.site_id == ^site_id,
      group_by: t.id,
      order_by: [desc: t.pinned, desc: count(at.article_id), asc: t.name],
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
    slug = slug(name)
    slug = if taken?(slug, site_id), do: slug <> "-news", else: slug

    Repo.insert!(%Tag{site_id: site_id, name: name, slug: slug},
      on_conflict: {:replace, [:slug]},
      conflict_target: [:site_id, :slug],
      returning: [:id]
    ).id
  end

  # Whether an address leads to something else, or did.
  defp taken?(slug, site_id, tag_id \\ 0) do
    others =
      from(t in Tag,
        where: t.site_id == ^site_id and t.id != ^tag_id,
        where: t.slug == ^slug or ^slug in t.old_slugs
      )

    slug in @reserved or Repo.exists?(others)
  end

  defp slug(name), do: name |> String.replace(~r/[.'’]/u, "") |> Slug.slugify(60)

  # "Interest Rates" and "interest rate" have the same one.
  defp key(name) do
    name
    |> slug()
    |> String.replace(~r/ies(?=-|$)/, "y")
    |> String.replace(~r/(?<=[a-z]{2}[^su\W])s(?=-|$)/, "")
  end

  ## The page's keyword

  @doc "The tags ready for a page that have no keyword for it, at most `limit`."
  def list_without_page_keyword(limit) do
    from(t in Tag,
      as: :tag,
      where: is_nil(t.page_keyword) and exists(enough_articles()),
      order_by: [asc: t.site_id, asc: t.id],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc "The keywords that the site's tag pages have."
  def list_page_keywords(site_id) do
    from(t in Tag,
      where: t.site_id == ^site_id and not is_nil(t.page_keyword),
      order_by: t.id,
      select: t.page_keyword
    )
    |> Repo.all()
  end

  @doc """
  Gives the tag's page the first of `keywords` whose address is free, and moves
  the page there. The old address redirects.
  """
  def put_page_keyword(%Tag{} = tag, keywords) do
    case Enum.find(keywords, &(not taken?(slug(&1), tag.site_id, tag.id))) do
      nil ->
        {:error, "no keyword of #{inspect(keywords)} is free"}

      keyword ->
        slug = slug(keyword)
        old_slugs = Enum.uniq([tag.slug | tag.old_slugs]) -- [slug]

        tag
        |> Ecto.Changeset.change(page_keyword: keyword, slug: slug, old_slugs: old_slugs)
        |> Repo.update()
    end
  end

  ## Guides

  # After this many answers that cannot be used, a guide stays unwritten.
  @max_tries 5

  @doc """
  The guides that tag pages lack, at most `limit`, for the newest tags first. Each
  is `{tag, locale, written}`. Those in other languages come once there is an
  English one to translate, and `written` is when that was.
  """
  def list_without_guide(limit) do
    source = Locales.source()

    from([k, tag: t] in with_keywords(false),
      left_join: g in TagGuide,
      on: g.tag_id == t.id and g.locale == k.locale,
      left_join: english in TagGuide,
      on: english.tag_id == t.id and english.locale == ^source and not is_nil(english.body),
      where: is_nil(g.tag_id) or (is_nil(g.body) and g.tries < @max_tries),
      where: k.locale == ^source or not is_nil(english.tag_id),
      order_by: [desc: k.locale == ^source, desc: t.id, asc: k.locale],
      limit: ^limit,
      select: {t, k.locale, english.inserted_at}
    )
    |> Repo.all()
  end

  @doc "The articles that say most about a tag: those mainly about it first, then the newest."
  def list_stories(%Tag{id: id}, limit) do
    from(a in Article,
      join: at in ArticleTag,
      on: at.article_id == a.id,
      where: at.tag_id == ^id,
      order_by: [desc: at.position == 0, desc: a.published_at, desc: a.id],
      limit: ^limit
    )
    |> Repo.all()
  end

  @doc "The category that most of a tag's articles are in, or nil when it has none."
  def main_category(%Tag{id: id}) do
    Repo.one(
      from c in Category,
        join: a in Article,
        on: a.category_id == c.id,
        join: at in ArticleTag,
        on: at.article_id == a.id,
        where: at.tag_id == ^id,
        group_by: c.id,
        order_by: [desc: count(a.id), asc: c.id],
        limit: 1
    )
  end

  @doc "The guide on a tag's page, or nil while it is not written."
  def get_guide(tag_id, locale) do
    Repo.one(
      from g in TagGuide,
        where: g.tag_id == ^tag_id and g.locale == ^locale and not is_nil(g.body)
    )
  end

  def put_guide(tag_id, locale, %{title: title, summary: summary, body: body}) do
    names =
      case Repo.get_by(TagKeywords, tag_id: tag_id, locale: locale) do
        nil -> []
        %{name: name, phrases: phrases} -> TagNames.list(name, phrases)
      end

    Repo.insert!(
      %TagGuide{
        tag_id: tag_id,
        locale: locale,
        title: title,
        summary: summary,
        body: body,
        names: names
      },
      on_conflict: {:replace, [:title, :summary, :body, :names, :updated_at]},
      conflict_target: [:tag_id, :locale]
    )
  end

  @doc """
  Gives a site a guide written by hand, on the page of the tag `name`, which
  is made if the site lacks it. The page has an address from the first of
  `keywords` that is free, and the keywords are the tag's English search
  phrases. The guide is shown at once in English and translated into the
  site's other languages; pinning a new text again has it translated again.

  `guide` has `title`, `summary` and `body`, like those Claude writes.
  """
  def pin(%Site{id: site_id}, %{name: name, keywords: keywords} = guide) do
    source = Locales.source()

    Repo.transact(fn ->
      tags = Repo.all(from t in Tag, where: t.site_id == ^site_id, select: {t.name, t.id})
      id = Enum.find_value(tags, fn {n, id} -> key(n) == key(name) && id end)
      tag = Repo.get!(Tag, id || insert_tag(site_id, name))

      with {:ok, tag} <- put_page_keyword(tag, keywords) do
        tag = tag |> Ecto.Changeset.change(pinned: true) |> Repo.update!()

        phrases =
          keywords |> Enum.map(&(&1 |> title_case() |> Phrase.clean())) |> Enum.filter(& &1)

        put_keywords(tag.id, source, %{name: tag.name, phrases: phrases})
        old = get_guide(tag.id, source)
        put_guide(tag.id, source, guide)

        if is_nil(old) or
             Map.take(old, [:title, :summary, :body]) !=
               Map.take(guide, [:title, :summary, :body]),
           do:
             Repo.delete_all(
               from g in TagGuide, where: g.tag_id == ^tag.id and g.locale != ^source
             )

        {:ok, tag}
      end
    end)
  end

  @doc """
  The site's guides written by hand, the newest first. Each is `%{tag:, guide:,
  translated:}`, with the English guide and the languages it has been
  translated into.
  """
  def list_pinned(%Site{id: site_id}) do
    source = Locales.source()

    pinned =
      from(t in Tag,
        join: g in TagGuide,
        on: g.tag_id == t.id and g.locale == ^source,
        where: t.site_id == ^site_id and t.pinned,
        order_by: [desc: g.updated_at, desc: t.id],
        select: {t, g}
      )
      |> Repo.all()

    translated =
      from(g in TagGuide,
        where: g.tag_id in ^Enum.map(pinned, &elem(&1, 0).id),
        where: g.locale != ^source and not is_nil(g.body),
        select: {g.tag_id, g.locale}
      )
      |> Repo.all()
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

    for {tag, guide} <- pinned,
        do: %{tag: tag, guide: guide, translated: Map.get(translated, tag.id, [])}
  end

  @doc "A guide written by hand: its tag, English guide and English search phrases."
  def get_pinned!(%Site{id: site_id}, tag_id) do
    source = Locales.source()
    tag = Repo.one!(from t in Tag, where: t.id == ^tag_id and t.site_id == ^site_id and t.pinned)
    keywords = Repo.get_by(TagKeywords, tag_id: tag.id, locale: source)
    %{tag: tag, guide: get_guide(tag.id, source), phrases: (keywords && keywords.phrases) || []}
  end

  @doc """
  Takes a guide written by hand off its page, in every language. The page
  comes back once its tag has three articles and Claude has written a guide.
  """
  def unpin(%Tag{} = tag) do
    Repo.transact(fn ->
      Repo.delete_all(from g in TagGuide, where: g.tag_id == ^tag.id)
      {:ok, tag |> Ecto.Changeset.change(pinned: false) |> Repo.update!()}
    end)
  end

  @doc "The address, `/<slug>`, that a keyword gives a page on a site, or nil when it is taken."
  def address(site_id, keyword, tag_id \\ 0) do
    case slug(keyword || "") do
      "" -> nil
      slug -> if taken?(slug, site_id, tag_id), do: nil, else: "/" <> slug
    end
  end

  @small_words ~w(a an and as at but by for from in into of on or the to vs with)

  # "best Google Analytics alternatives" is "Best Google Analytics Alternatives".
  defp title_case(phrase) do
    phrase
    |> String.split(" ", trim: true)
    |> Enum.with_index()
    |> Enum.map_join(" ", fn {word, i} ->
      if i > 0 and word in @small_words, do: word, else: upcase_first(word)
    end)
  end

  defp upcase_first(<<first::utf8, rest::binary>>), do: String.upcase(<<first::utf8>>) <> rest

  @doc "Counts an answer for a guide that could not be used."
  def failed_guide(tag_id, locale) do
    Repo.insert!(%TagGuide{tag_id: tag_id, locale: locale, tries: 1},
      on_conflict: [inc: [tries: 1]],
      conflict_target: [:tag_id, :locale]
    )
  end

  @doc """
  The site's guides in `locale` that an article can link to in its text, as
  `RNewsWeb.Site.Interlinks` takes them.
  """
  def list_guide_links(%Article{} = article, locale) do
    from(g in TagGuide,
      join: t in assoc(g, :tag),
      left_join: at in ArticleTag,
      on: at.tag_id == t.id and at.article_id == ^article.id,
      where: t.site_id == ^article.site_id and g.locale == ^locale and not is_nil(g.body),
      order_by: t.id,
      select: %{
        article: %{tag: t.slug, title: g.title},
        names: g.names,
        own?: not is_nil(at.tag_id)
      }
    )
    |> Repo.all()
  end

  ## Search phrases

  @doc """
  The tags ready for a page that lack a name and phrases in a language of
  their site, as `{tag, locale}`, at most `limit`, the newest tags first.
  """
  def list_without_keywords(limit) do
    tags =
      from(t in Tag,
        as: :tag,
        join: s in assoc(t, :site),
        where: t.pinned or exists(enough_articles()),
        order_by: [desc: t.id],
        preload: [
          site: s,
          keywords: ^from(k in TagKeywords, select: struct(k, [:tag_id, :locale, :updated_at]))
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
      left_join: g in TagGuide,
      on: g.tag_id == t.id and g.locale == k.locale and not is_nil(g.body),
      where: t.site_id == ^site_id and k.locale == ^locale,
      where: k.updated_at >= ^since or g.updated_at >= ^since,
      order_by: t.slug,
      select: %{
        slug: t.slug,
        updated_at: type(fragment("greatest(?, ?)", k.updated_at, g.updated_at), :utc_datetime)
      }
    )
    |> Repo.all()
  end

  @doc "The tag whose page is at this address, or was."
  def get_tag(%Site{id: site_id}, slug) do
    Repo.one(
      from t in Tag,
        where: t.site_id == ^site_id and (t.slug == ^slug or ^slug in t.old_slugs),
        order_by: [desc: t.slug == ^slug],
        limit: 1
    )
  end

  @doc "The tag's name in each language it has a page in."
  def names(%Tag{id: id}) do
    from(k in with_page(), where: k.tag_id == ^id, select: {k.locale, k.name})
    |> Repo.all()
    |> Map.new()
  end

  # The names and phrases of tags in the languages where they have a page. A
  # tag without a keyword has none yet, because its address would change.
  defp with_page, do: with_keywords(true)

  # Like `with_page/0`. Without `guide?`, a pinned tag also counts in the
  # languages its guide is still to be translated into.
  defp with_keywords(guide?) do
    source = Locales.source()

    translated =
      from(at in enough_articles(),
        join: t in ArticleTranslation,
        on: t.article_id == at.article_id and t.locale == parent_as(:keywords).locale
      )

    guide =
      from(g in TagGuide,
        where: g.tag_id == parent_as(:tag).id and g.locale == parent_as(:keywords).locale,
        where: not is_nil(g.body),
        select: 1
      )

    pinned =
      if guide?,
        do: dynamic([tag: t], t.pinned and exists(guide)),
        else: dynamic([tag: t], t.pinned)

    from(k in TagKeywords,
      as: :keywords,
      join: t in assoc(k, :tag),
      as: :tag,
      where: not is_nil(t.page_keyword),
      where:
        ^dynamic(
          [k, tag: t],
          (k.locale == ^source and (t.pinned or exists(enough_articles()))) or
            (k.locale != ^source and (^pinned or exists(translated)))
        )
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
