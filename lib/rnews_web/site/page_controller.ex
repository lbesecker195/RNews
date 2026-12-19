defmodule RNewsWeb.Site.PageController do
  @moduledoc """
  The pages of a news site. A translated edition only has the articles that
  are translated: the address of any other leads to its category until then,
  so search engines never find the English text twice.
  """
  use RNewsWeb, :controller

  alias RNews.{Locales, News, Sites}
  alias RNews.News.{Article, CommonWords, Tags}
  alias RNews.Sites.Category
  alias RNewsWeb.Site.{HeroImage, Interlinks, MissingPage, Paths}

  @per_page 20
  @min_links 3
  @description_length 160

  plug :put_locale
  plug :load_menu

  def home(conn, _params) do
    site = conn.assigns.current_site
    locale = conn.assigns.locale
    articles = list_recent(site, locale, limit: 13)

    sections =
      if length(conn.assigns.categories) > 1 do
        for category <- conn.assigns.categories,
            items = list_recent(site, locale, category: category, limit: 4),
            items != [],
            do: {category, items}
      else
        []
      end

    conn
    |> put_seo(
      title: "#{home_title(conn)} · #{site.name}",
      description: describe(if(locale == Locales.source(), do: site.tagline), articles),
      path_fun: &Paths.home_path/1
    )
    |> assign(:rss_path, Paths.rss_path(locale))
    |> render(:home, articles: articles, sections: sections)
  end

  def category(conn, %{"category" => slug} = params) do
    site = conn.assigns.current_site
    locale = conn.assigns.locale

    case Sites.get_public_category(site, slug) do
      nil ->
        case Sites.get_renamed_category(site, slug) do
          nil -> not_found(conn, params)
          category -> moved(conn, Paths.category_path(locale, category.slug))
        end

      category ->
        page = params |> Map.get("page", "1") |> parse_page()
        total = News.count_articles(category, locale)

        articles =
          list_recent(site, locale,
            category: category,
            limit: @per_page,
            offset: (page - 1) * @per_page
          )

        name = Category.localized_name(category, locale)
        # Its first search phrase, such as "Latest AI news today", or its name.
        heading = Sites.headline_keyword(category, locale, 0)
        title = if heading == name, do: latest_news([name]), else: heading

        conn
        |> put_seo(
          title: "#{title} · #{site.name}",
          description: describe(latest_from(name, site), articles),
          path_fun: &Paths.category_path(&1, category.slug),
          page: page
        )
        |> assign(:current_category, category)
        |> assign(:rss_path, Paths.rss_path(locale, category.slug))
        |> render_list(
          heading: heading,
          months: News.list_months(category, locale),
          guide: nil,
          hero: nil,
          list_path: Paths.category_path(locale, category.slug),
          articles: articles,
          page: page,
          has_next?: page * @per_page < total
        )
    end
  end

  @doc "All of a category's articles of one month."
  def archive(conn, %{"category" => slug, "month" => month} = params) do
    site = conn.assigns.current_site
    locale = conn.assigns.locale
    category = Sites.get_public_category(site, slug)
    renamed = if is_nil(category), do: Sites.get_renamed_category(site, slug)

    case Date.from_iso8601(month <> "-01") do
      {:ok, first} when renamed != nil ->
        moved(conn, Paths.archive_path(locale, renamed.slug, first))

      {:ok, first} when category != nil ->
        case News.list_month(category, locale, first) do
          [] -> not_found(conn, params)
          articles -> show_archive(conn, category, first, articles)
        end

      _ ->
        not_found(conn, params)
    end
  end

  defp show_archive(conn, category, month, articles) do
    %{current_site: site, locale: locale} = conn.assigns
    locales = News.month_locales(category, month)

    heading =
      dgettext("site", "%{category} news: %{month}",
        category: Category.localized_name(category, locale),
        month: Locales.month_year(locale, month)
      )

    conn
    |> put_seo(
      title: "#{heading} · #{site.name}",
      description: describe(heading, articles),
      path_fun:
        &if(&1 in locales,
          do: Paths.archive_path(&1, category.slug, month),
          else: Paths.category_path(&1, category.slug)
        ),
      locales: locales
    )
    |> assign(:current_category, category)
    |> assign(:rss_path, Paths.rss_path(locale, category.slug))
    |> render(:listing,
      heading: heading,
      keyword: Sites.headline_keyword(category, locale, 0),
      guide: nil,
      hero: nil,
      month: month,
      months: News.list_months(category, locale),
      list_path: Paths.archive_path(locale, category.slug, month),
      articles: articles,
      page: 1,
      has_next?: false
    )
  end

  @doc "`/es` is a language's front page, and `/bitcoin` a tag's page in English."
  def home_or_tag(conn, %{"locale_or_tag" => part} = params) do
    if part in Sites.locales(conn.assigns.current_site),
      do: home(conn, params),
      else: tag(conn, Map.put(params, "tag", part))
  end

  def tag(conn, %{"tag" => slug} = params) do
    site = conn.assigns.current_site
    locale = conn.assigns.locale
    tag = Tags.get_tag(site, slug)
    names = if tag, do: Tags.names(tag), else: %{}

    cond do
      is_nil(tag) ->
        not_found(conn, params)

      is_nil(names[locale]) ->
        # It gets its page in this language once enough of its articles are
        # translated, so this redirect is temporary.
        redirect(conn, to: with_query(conn, Paths.home_path(locale)))

      conn.request_path != Paths.tag_path(locale, tag.slug) ->
        moved(conn, Paths.tag_path(locale, tag.slug))

      true ->
        page = params |> Map.get("page", "1") |> parse_page()
        guide = if page == 1, do: Tags.get_guide(tag.id, locale)
        hero = if guide, do: guide_hero(site, tag)
        offset = (page - 1) * @per_page
        # One more than the page shows, to see if there is a next page.
        articles = list_recent(site, locale, tag: tag, limit: @per_page + 1, offset: offset)

        conn
        |> put_seo(
          title: "#{if(guide, do: guide.title, else: names[locale])} · #{site.name}",
          description:
            if(guide,
              do: guide.summary,
              else: describe(latest_from(names[locale], site), articles)
            ),
          type: if(guide, do: "article"),
          page: page,
          path_fun: &if(names[&1], do: Paths.tag_path(&1, tag.slug), else: Paths.home_path(&1)),
          locales: Map.keys(names),
          image: hero && hero.share
        )
        |> render_list(
          heading: names[locale],
          guide: guide,
          hero: hero,
          # Without related articles, its text gets no links.
          guide_blocks: if(guide, do: Interlinks.blocks(Article.paragraphs(guide), []), else: []),
          list_path: Paths.tag_path(locale, tag.slug),
          articles: Enum.take(articles, @per_page),
          page: page,
          has_next?: length(articles) > @per_page
        )
    end
  end

  # A page past the end of a list leads to its start.
  defp render_list(conn, assigns) do
    if assigns[:page] > 1 and assigns[:articles] == [],
      do: redirect(conn, to: assigns[:list_path]),
      else: render(conn, :listing, assigns)
  end

  defp guide_hero(site, tag) do
    HeroImage.for_path(site, Tags.main_category(tag), Paths.tag_path(Locales.source(), tag.slug))
  end

  def article(conn, %{"slug" => slug} = params) do
    site = conn.assigns.current_site
    locale = conn.assigns.locale

    case News.get_public_article(site, slug, locale) do
      nil ->
        not_found(conn, params)

      article when article.locale != locale ->
        # It will be there once it is translated, so this redirect is temporary.
        redirect(conn, to: with_query(conn, Paths.category_path(locale, article.category.slug)))

      article ->
        path = Paths.article_path(locale, article)

        if conn.request_path == path,
          do: show_article(conn, article),
          else: moved(conn, path)
    end
  end

  defp show_article(conn, article) do
    site = conn.assigns.current_site
    {links, related} = links(site, article, conn.assigns.locale)
    locales = News.article_locales(article)

    hero =
      HeroImage.for_path(site, article.category, Paths.article_path(Locales.source(), article))

    conn
    |> put_seo(
      title: "#{article.title} · #{site.name}",
      description: article.summary,
      # In the language menu, the others lead to the category.
      path_fun:
        &if(&1 in locales,
          do: Paths.article_path(&1, article),
          else: Paths.category_path(&1, article.category.slug)
        ),
      locales: locales,
      type: "article",
      image: hero && hero.share
    )
    |> assign(:current_category, article.category)
    |> render(:article,
      article: article,
      hero: hero,
      keyword: Sites.headline_keyword(article.category, conn.assigns.locale, article.id),
      blocks: blocks(site, article, links),
      tags: tags(conn, article),
      related: related
    )
  end

  # Links to the pages of the article's tags.
  defp tags(conn, article) do
    for tag <- Tags.list_for_article(article, conn.assigns.locale) do
      %{
        path: Paths.tag_path(conn.assigns.locale, tag.slug),
        text: Tags.link_text(tag, conn.request_path)
      }
    end
  end

  defp moved(conn, path) do
    conn
    |> put_status(:moved_permanently)
    |> redirect(to: with_query(conn, path))
  end

  defp with_query(%{query_string: ""}, path), do: path
  defp with_query(%{query_string: query}, path), do: path <> "?" <> query

  defp list_recent(site, locale, opts),
    do: News.list_recent(site, [locale: locale, translated_only: true] ++ opts)

  defp blocks(_site, article, []), do: Interlinks.blocks(Article.paragraphs(article), [])

  defp blocks(site, article, links) do
    common = CommonWords.get(site.id, article.locale)
    guides = if links?(article), do: Tags.list_guide_links(article, article.locale), else: []
    Interlinks.blocks(Article.paragraphs(article), links, common, guides)
  end

  # An article's text links to others once it is a day old.
  defp links?(article),
    do: not DateTime.after?(DateTime.add(article.published_at, 1, :day), DateTime.utc_now())

  # The articles this one links to in its text, the newest ones first, and those
  # shown below it. One with few related ones also links to the newest in its
  # category.
  defp links(site, article, locale) do
    recent =
      site
      |> list_recent(locale, category: article.category, limit: 10)
      |> Enum.reject(&(&1.id == article.id))

    if links?(article) do
      links = News.list_links(article)
      linked = Enum.map(links, & &1.article.id)
      recent = Enum.reject(recent, &(&1.id in linked))
      extra = Enum.take(recent, max(@min_links - length(links), 0))
      extra_links = Enum.map(extra, &%{article: &1, score: 0.0})

      {links ++ extra_links, Enum.take(recent -- extra, 4)}
    else
      {[], Enum.take(recent, 4)}
    end
  end

  @doc "Sends the reader to the category the address names, or to the front page."
  def not_found(conn, _params) do
    %{current_site: site, categories: categories} = conn.assigns

    case MissingPage.path(conn.path_info, categories, Sites.locales(site)) do
      nil -> render_not_found(conn)
      path -> moved(conn, path)
    end
  end

  defp render_not_found(conn) do
    conn
    |> put_status(:not_found)
    |> put_seo(
      title: dgettext("site", "Page not found"),
      description: "",
      path_fun: &Paths.home_path/1
    )
    |> assign(:noindex, true)
    |> render(:not_found)
  end

  ## Plugs

  defp put_locale(conn, _opts) do
    site = conn.assigns.current_site
    locales = Sites.locales(site)

    locale =
      case conn.params do
        %{"locale_or_tag" => part} -> if part in locales, do: part, else: Locales.source()
        params -> params["locale"] || Locales.source()
      end

    if locale in locales do
      Gettext.put_locale(RNewsWeb.Gettext, locale)
      assign(conn, :locale, locale)
    else
      Gettext.put_locale(RNewsWeb.Gettext, Locales.source())

      conn
      |> assign(:locale, Locales.source())
      |> load_menu([])
      |> not_found(%{})
      |> halt()
    end
  end

  defp load_menu(%{assigns: %{categories: _}} = conn, _opts), do: conn

  defp load_menu(conn, _opts) do
    conn
    |> assign(:categories, Sites.list_public_categories(conn.assigns.current_site))
    |> assign(:current_category, nil)
  end

  # Title, description, canonical URL and the hreflang alternates of the
  # same page in every language the site publishes, or those in `:locales`.
  # The later pages of a list (`:page`) have other articles in each language, so
  # they are nobody's alternates, and each is its own canonical page.
  defp put_seo(conn, opts) do
    site = conn.assigns.current_site
    base = Sites.public_url(site)
    path_fun = Keyword.fetch!(opts, :path_fun)
    locales = Sites.locales(site)
    page = opts[:page] || 1

    alternates =
      if page == 1,
        do: Enum.filter(locales, &(&1 in Keyword.get(opts, :locales, locales))),
        else: []

    {title, query} =
      if page == 1,
        do: {opts[:title], ""},
        else:
          {"#{opts[:title]} · #{dgettext("site", "Page %{number}", number: page)}",
           "?page=#{page}"}

    conn
    |> assign(:page_title, title)
    |> assign(:page_description, opts[:description])
    |> assign(:og_type, opts[:type] || "website")
    |> assign(:og_image, opts[:image] && base <> opts[:image])
    |> assign(:page_path, path_fun.(conn.assigns.locale))
    |> assign(:canonical_url, base <> path_fun.(conn.assigns.locale) <> query)
    |> assign(:locale_paths, Map.new(locales, &{&1, path_fun.(&1)}))
    |> assign(:alternates, Enum.map(alternates, &{Locales.html_lang(&1), base <> path_fun.(&1)}))
    |> assign(:x_default_url, base <> path_fun.(Locales.source()))
  end

  defp home_title(conn) do
    %{current_site: site, locale: locale, categories: categories} = conn.assigns

    case site.home_titles do
      %{^locale => title} ->
        String.replace(title, "{languages}", "#{length(Sites.locales(site))}")

      _ ->
        categories |> Enum.map(&Category.localized_name(&1, locale)) |> latest_news()
    end
  end

  # As many of the topics as a search result has room for.
  defp latest_news([]), do: dgettext("site", "Latest")

  defp latest_news(topics) do
    count =
      topics
      |> Enum.scan("", &"#{&2}, #{&1}")
      |> Enum.count(&(String.length(&1) <= 45))

    dgettext("site", "Latest news: %{topics}",
      topics: topics |> Enum.take(max(count, 1)) |> Enum.join(", ")
    )
  end

  defp latest_from(name, site) do
    dgettext("site", "The latest %{category} news from %{site}.", category: name, site: site.name)
  end

  # A description that changes with the news: `lead`, and as many of the newest
  # headlines as fit, but at least one.
  defp describe(lead, articles) do
    [first | rest] =
      case Enum.reject([lead | Enum.map(articles, & &1.title)], &(&1 in [nil, ""])) do
        [] -> [""]
        parts -> parts
      end

    Enum.reduce_while(rest, first, fn title, text ->
      longer = text <> separator(text) <> title

      if String.length(longer) <= @description_length or text == lead,
        do: {:cont, longer},
        else: {:halt, text}
    end)
  end

  defp separator(text), do: if(text =~ ~r/[.!?。।۔።]$/u, do: " ", else: " · ")

  defp parse_page(value) do
    case Integer.parse(to_string(value)) do
      {page, ""} when page > 0 and page < 10_000 -> page
      _ -> 1
    end
  end
end
