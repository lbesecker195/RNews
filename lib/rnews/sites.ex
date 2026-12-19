defmodule RNews.Sites do
  @moduledoc """
  News sites and their categories.

  Dashboard functions take the caller's `RNews.Accounts.Scope` and only ever
  touch sites that scope owns. Public functions (`site_for_host/1` and the
  `list_public_*` family) serve the customer-facing news sites.
  """

  import Ecto.Query, warn: false

  alias RNews.Repo
  alias RNews.Accounts.Scope
  alias RNews.Sites.{Category, HeadlineKeyword, HostCache, Site}

  ## Configuration

  @doc "The host the SaaS dashboard is served on, e.g. `rnews.app`."
  def app_host, do: Application.fetch_env!(:rnews, :app_host)

  @doc "Every site gets `<slug>.<sites_domain>`, e.g. `acme.rnews.site`."
  def sites_domain, do: Application.fetch_env!(:rnews, :sites_domain)

  @doc """
  The hostname a site's custom domain must CNAME to: the site's own
  subdomain. Because the target names the site, a passing DNS check proves
  the domain's owner meant *this* site, so nobody can claim a domain that is
  not theirs.
  """
  def cname_target(%Site{} = site), do: subdomain_host(site)

  @doc "The hostname a site is published at by default."
  def subdomain_host(%Site{slug: slug}), do: "#{slug}.#{sites_domain()}"

  @doc """
  The canonical public base URL of a site: its custom domain once DNS is
  verified, otherwise its subdomain.
  """
  def public_url(%Site{} = site) do
    host =
      if site.custom_domain && site.domain_verified_at,
        do: site.custom_domain,
        else: subdomain_host(site)

    base_url(host)
  end

  @doc "The subdomain URL, which always works even before DNS is set up."
  def subdomain_url(%Site{} = site), do: base_url(subdomain_host(site))

  def base_url(host) do
    scheme = Application.get_env(:rnews, :public_scheme, "https")

    port =
      case Application.get_env(:rnews, :public_port) do
        nil -> ""
        port -> ":#{port}"
      end

    "#{scheme}://#{host}#{port}"
  end

  ## Host routing

  @doc """
  Finds the site a request host belongs to, or `nil` when the host is the
  dashboard (or unknown).

  Lookups are cached for a minute, so a busy news site costs no database
  queries to route.
  """
  def site_for_host(host) when is_binary(host) do
    host = host |> String.downcase() |> String.trim_trailing(".")

    if host == app_host() or host == "www." <> app_host() or ip_address?(host) do
      nil
    else
      HostCache.fetch(host, fn -> lookup_host(host) end)
    end
  end

  def site_for_host(_), do: nil

  @doc "Finds a site by its slug, cached like `site_for_host/1`."
  def site_for_slug(slug) do
    host = subdomain_host(%Site{slug: slug})
    HostCache.fetch(host, fn -> lookup_host(host) end)
  end

  defp lookup_host(host) do
    suffix = "." <> sites_domain()

    if String.ends_with?(host, suffix) do
      slug = String.replace_suffix(host, suffix, "")
      if String.contains?(slug, "."), do: nil, else: Repo.get_by(Site, slug: slug)
    else
      # Only verified custom domains are served (and get TLS certificates).
      from(s in Site, where: s.custom_domain == ^host and not is_nil(s.domain_verified_at))
      |> Repo.one()
    end
  end

  defp ip_address?(host), do: match?({:ok, _}, :inet.parse_address(String.to_charlist(host)))

  ## Sites (dashboard)

  def subscribe_sites(%Scope{} = scope) do
    Phoenix.PubSub.subscribe(RNews.PubSub, "user:#{scope.user.id}:sites")
  end

  @doc "Subscribes to article and category updates for one site."
  def subscribe_site(%Site{id: id}), do: Phoenix.PubSub.subscribe(RNews.PubSub, "site:#{id}")

  @doc false
  def broadcast_site(site_id, message),
    do: Phoenix.PubSub.broadcast(RNews.PubSub, "site:#{site_id}", message)

  def list_sites(%Scope{} = scope) do
    from(s in Site, where: s.user_id == ^scope.user.id, order_by: [asc: s.inserted_at, asc: s.id])
    |> Repo.all()
  end

  @doc "Sites with their category and article counts, for the dashboard."
  def list_sites_with_stats(%Scope{} = scope) do
    sites = list_sites(scope)
    ids = Enum.map(sites, & &1.id)

    category_counts =
      from(c in Category,
        where: c.site_id in ^ids,
        group_by: c.site_id,
        select: {c.site_id, count(c.id)}
      )
      |> Repo.all()
      |> Map.new()

    article_stats =
      from(a in RNews.News.Article,
        where: a.site_id in ^ids,
        group_by: a.site_id,
        select: {a.site_id, {count(a.id), max(a.published_at)}}
      )
      |> Repo.all()
      |> Map.new()

    Enum.map(sites, fn site ->
      {articles, last_published} = Map.get(article_stats, site.id, {0, nil})

      %{
        site: site,
        categories: Map.get(category_counts, site.id, 0),
        articles: articles,
        last_published_at: last_published
      }
    end)
  end

  def get_site!(%Scope{} = scope, id) do
    Repo.get_by!(Site, id: id, user_id: scope.user.id)
  end

  def create_site(%Scope{} = scope, attrs) do
    changeset = %Site{} |> Site.changeset(attrs, scope) |> RNews.Billing.validate_languages()

    with {:ok, site} <- Repo.insert(changeset) do
      HostCache.clear()
      {:ok, site}
    end
  end

  def update_site(%Scope{} = scope, %Site{} = site, attrs) do
    true = site.user_id == scope.user.id

    changeset = site |> Site.changeset(attrs, scope) |> RNews.Billing.validate_languages()

    with {:ok, site} <- Repo.update(changeset) do
      HostCache.clear()
      {:ok, site}
    end
  end

  def delete_site(%Scope{} = scope, %Site{} = site) do
    true = site.user_id == scope.user.id

    with {:ok, site} <- Repo.delete(site) do
      HostCache.clear()
      {:ok, site}
    end
  end

  def change_site(%Scope{} = scope, %Site{} = site, attrs \\ %{}) do
    site = %{site | header_links_text: Site.header_links_text(site)}
    site |> Site.changeset(attrs, scope) |> RNews.Billing.validate_languages()
  end

  @doc """
  Checks that the site's custom domain is a CNAME for `cname_target/1` and
  marks it verified. Fails if another site already holds the domain.
  """
  def verify_domain(%Scope{} = scope, %Site{custom_domain: domain} = site)
      when is_binary(domain) do
    scope |> get_site!(site.id) |> check_domain()
  end

  def verify_domain(_scope, _site), do: {:error, "Add a custom domain first."}

  @doc """
  Re-checks every unverified custom domain claimed in the last week, so a
  customer's CNAME goes live within minutes without pressing "Check DNS".
  Run by the scheduler. Returns how many domains were verified.
  """
  def verify_pending_domains do
    since = DateTime.add(DateTime.utc_now(:second), -7, :day)

    from(s in Site,
      where:
        not is_nil(s.custom_domain) and is_nil(s.domain_verified_at) and s.updated_at >= ^since
    )
    |> Repo.all()
    |> Enum.count(&match?({:ok, _}, check_domain(&1)))
  end

  defp check_domain(%Site{custom_domain: domain} = site) do
    with :ok <- RNews.Sites.DomainCheck.check(domain, cname_target(site)) do
      # Every page has a new address, so search engines need all of them again.
      site
      |> Ecto.Changeset.change(domain_verified_at: DateTime.utc_now(:second), indexnow_at: nil)
      |> Ecto.Changeset.unique_constraint(:custom_domain,
        name: :sites_verified_custom_domain_index,
        message: "is already connected to another site"
      )
      |> Repo.update()
      |> case do
        {:ok, site} ->
          HostCache.clear()
          {:ok, site}

        {:error, _changeset} ->
          {:error, "#{domain} is already connected to another site."}
      end
    end
  end

  ## Categories (dashboard)

  def list_categories(%Site{id: site_id}) do
    from(c in Category, where: c.site_id == ^site_id, order_by: [asc: c.position, asc: c.id])
    |> Repo.all()
  end

  def get_category!(%Site{id: site_id}, id), do: Repo.get_by!(Category, id: id, site_id: site_id)

  def create_category(%Site{} = site, attrs) do
    position =
      from(c in Category, where: c.site_id == ^site.id, select: coalesce(max(c.position), -1))
      |> Repo.one()

    result =
      %Category{site_id: site.id, position: position + 1, next_run_at: DateTime.utc_now(:second)}
      |> Category.changeset(attrs)
      |> RNews.Billing.validate_allowance(site.user_id)
      |> Repo.insert()

    with {:ok, category} <- result do
      RNews.Workers.TranslateCategory.enqueue(category)
      RNews.Workers.WriteHeadlineKeywords.enqueue(category)
      broadcast_site(site.id, {:category_changed, category})
      {:ok, category}
    end
  end

  def update_category(%Category{} = category, attrs) do
    owner_id = Repo.one!(from s in Site, where: s.id == ^category.site_id, select: s.user_id)

    changeset =
      category
      |> Category.changeset(attrs)
      |> RNews.Billing.validate_allowance(owner_id)

    name_changed? = Ecto.Changeset.changed?(changeset, :name)

    about_changed? =
      Enum.any?([:name, :description, :keywords], &Ecto.Changeset.changed?(changeset, &1))

    with {:ok, category} <- Repo.update(changeset) do
      if name_changed?, do: RNews.Workers.TranslateCategory.enqueue(category)
      if about_changed?, do: RNews.Workers.WriteHeadlineKeywords.enqueue(category)
      broadcast_site(category.site_id, {:category_changed, category})
      {:ok, category}
    end
  end

  def delete_category(%Category{} = category) do
    with {:ok, category} <- Repo.delete(category) do
      broadcast_site(category.site_id, {:category_deleted, category})
      {:ok, category}
    end
  end

  def change_category(%Category{} = category, attrs \\ %{}) do
    category = %{category | keywords_text: Category.keywords_text(category)}
    Category.changeset(category, attrs)
  end

  @doc "Stores the category name translations produced by the translator."
  def put_category_translations(%Category{} = category, translations) when is_map(translations) do
    {:ok, category} =
      category
      |> Ecto.Changeset.change(
        name_translations: Map.merge(category.name_translations, translations)
      )
      |> Repo.update()

    broadcast_site(category.site_id, {:category_changed, category})
    {:ok, category}
  end

  @doc """
  Replaces a category's search phrases in `locale`, which are shown above its
  headlines. Keep them in the same order in every language.
  """
  def put_headline_keywords(%Category{id: id}, locale, phrases) when is_list(phrases) do
    rows =
      phrases
      |> Enum.with_index()
      |> Enum.map(fn {phrase, position} ->
        %{category_id: id, locale: locale, position: position, phrase: phrase}
      end)

    Repo.transaction(fn ->
      Repo.delete_all(headline_keywords_query(id, locale))

      rows
      |> Enum.chunk_every(1_000)
      |> Enum.each(&Repo.insert_all(HeadlineKeyword, &1))

      length(rows)
    end)
  end

  @doc "A category's search phrases in `locale`, in order."
  def list_headline_keywords(%Category{id: id}, locale) do
    headline_keywords_query(id, locale)
    |> order_by([k], k.position)
    |> select([k], k.phrase)
    |> Repo.all()
  end

  @doc """
  The search phrase shown above an article's headline, such as "Best Science
  News of 2026". Articles take turns with the category's phrases, so the same
  article has the same phrase, translated, in every language once they are
  all translated. `{year}` in one is the current year. Falls back to the
  category's name.
  """
  def headline_keyword(%Category{id: id} = category, locale, article_id) do
    count = headline_keywords_query(id, locale) |> select([k], count()) |> Repo.one()

    phrase =
      count > 0 &&
        headline_keywords_query(id, locale)
        |> where([k], k.position == ^rem(article_id, count))
        |> select([k], k.phrase)
        |> Repo.one()

    if phrase,
      do: RNews.News.Phrase.show(phrase),
      else: Category.localized_name(category, locale)
  end

  defp headline_keywords_query(category_id, locale) do
    from k in HeadlineKeyword, where: k.category_id == ^category_id and k.locale == ^locale
  end

  @doc "Records the outcome of a generation run."
  def record_run(%Category{} = category, status, error \\ nil) do
    now = DateTime.utc_now(:second)

    # A finished run (scheduled or "Generate now") restarts the interval, so
    # a manual run is not followed by a scheduled one minutes later.
    schedule =
      if status in [:ok, :skipped],
        do: [next_run_at: next_run_at(category, now)],
        else: []

    {:ok, category} =
      category
      |> Ecto.Changeset.change(
        [
          last_run_at: now,
          last_status: to_string(status),
          last_error: error && String.slice(error, 0, 2000)
        ] ++ schedule
      )
      |> Repo.update()

    broadcast_site(category.site_id, {:category_changed, category})
    {:ok, category}
  end

  @doc """
  Claims every enabled category whose next run is due, pushing its
  `next_run_at` forward (`next_run_at/2`). Returns the claimed categories.
  """
  def claim_due_categories(now \\ DateTime.utc_now(:second)) do
    Repo.transact(fn ->
      # Only accounts that may publish: a subscription, or billing_exempt.
      # Others stay due and run on the first tick after they subscribe.
      statuses = RNews.Billing.publishing_statuses()

      publishing_sites =
        from(s in Site,
          join: u in RNews.Accounts.User,
          on: u.id == s.user_id,
          where: u.billing_exempt or u.subscription_status in ^statuses,
          select: s.id
        )

      due =
        from(c in Category,
          where: c.enabled and (is_nil(c.next_run_at) or c.next_run_at <= ^now),
          where: c.site_id in subquery(publishing_sites),
          lock: "FOR UPDATE SKIP LOCKED"
        )
        |> Repo.all()

      Enum.each(due, fn category ->
        category
        |> Ecto.Changeset.change(next_run_at: next_run_at(category, now))
        |> Repo.update!()
      end)

      {:ok, due}
    end)
  end

  @doc """
  When a category that runs at `now` is to run next: after its interval, or, if
  it publishes once a day or less often and its site has a `daily_start`, at
  that time of the day it is due. That is at least an hour away, so a manual
  run is not followed by a scheduled one minutes later.
  """
  def next_run_at(%Category{interval_hours: interval} = category, now) do
    daily_start =
      if interval >= 24, do: next_daily_start(category, DateTime.add(now, interval - 23, :hour))

    daily_start || DateTime.add(now, interval, :hour)
  end

  # The first daily start of the category's site after `time`, or nil if the
  # site has none. Postgres knows the time zones, and when their clocks change.
  defp next_daily_start(%Category{site_id: site_id}, time) do
    Repo.one(
      from s in Site,
        where: s.id == ^site_id and not is_nil(s.daily_start),
        select:
          type(
            fragment(
              """
              timezone('UTC', timezone(?, date_trunc('day',
                timezone(?, timezone('UTC', ?::timestamp)) - ?::interval) + interval '1 day' + ?::interval))
              """,
              s.time_zone,
              s.time_zone,
              ^DateTime.to_naive(time),
              s.daily_start,
              s.daily_start
            ),
            :utc_datetime
          )
    )
  end

  ## Public site

  @doc """
  The sections readers see. One that is switched off and has no articles yet
  is left out, so nobody finds an empty section.
  """
  def list_public_categories(%Site{id: site_id}) do
    from(c in public_categories(),
      where: c.site_id == ^site_id,
      order_by: [asc: c.position, asc: c.id]
    )
    |> Repo.all()
  end

  def get_public_category(%Site{id: site_id}, slug) do
    from(c in public_categories(), where: c.site_id == ^site_id and c.slug == ^slug)
    |> Repo.one()
  end

  defp public_categories do
    from(c in Category,
      as: :category,
      where:
        c.enabled or
          exists(
            from(a in RNews.News.Article,
              where: a.category_id == parent_as(:category).id,
              select: 1
            )
          )
    )
  end

  @doc "The category that had `slug` before, most recently renamed first."
  def get_renamed_category(%Site{id: site_id}, slug) do
    from(c in Category,
      where: c.site_id == ^site_id and ^slug in c.old_slugs,
      order_by: [desc: c.updated_at],
      limit: 1
    )
    |> Repo.one()
  end

  def get_site_by_slug(slug) when is_binary(slug), do: Repo.get_by(Site, slug: slug)

  @doc "The locales a site publishes in: English plus its enabled translations."
  def locales(%Site{translation_locales: locales}) do
    [RNews.Locales.source() | Enum.filter(RNews.Locales.translations(), &(&1 in (locales || [])))]
  end
end
