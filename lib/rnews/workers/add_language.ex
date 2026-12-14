defmodule RNews.Workers.AddLanguage do
  @moduledoc """
  Adds a language to a site that already has articles:

      RNews.Workers.AddLanguage.enqueue(site, "sw")

  First it has the site's articles translated. Once nine in ten can be read in
  the language, it switches the language on, so nobody finds an empty edition.
  From then on new articles and the guides of tags are translated into it too,
  like into the site's other languages. Older articles are translated only with
  credit to spare (`RNews.Budget`), so this can take until there is. The waiting is done by the job itself,
  so it goes on after a restart, or after the API was out of credit.

  A language that is new in `RNews.Locales` has no names yet for the sections
  that exist. Until they get them (`RNews.Sites.put_category_translations/2`),
  its menu has the English ones.
  """
  use Oban.Worker,
    queue: :default,
    unique: [
      period: :infinity,
      keys: [:site_id, :locale],
      # Not `:executing`, as the first job queues the one that waits.
      states: [:available, :scheduled, :retryable]
    ]

  import Ecto.Query, warn: false

  alias RNews.{News, Repo, Sites}
  alias RNews.Sites.{HostCache, Site}
  alias RNews.Workers.{TranslateArticles, TranslateHeadlineKeywords}

  @check_seconds 600

  def enqueue(%Site{id: id}, locale) do
    if locale in RNews.Locales.translations(),
      do: %{site_id: id, locale: locale} |> new() |> Oban.insert(),
      else: {:error, "RNews does not have the language #{inspect(locale)}"}
  end

  @impl Oban.Worker
  def perform(%Oban.Job{args: %{"site_id" => id, "locale" => locale} = args}) do
    site = Repo.get(Site, id)

    cond do
      is_nil(site) -> {:cancel, "site #{id} no longer exists"}
      locale in site.translation_locales -> {:cancel, "#{site.slug} already has #{locale}"}
      last_id = args["last_id"] -> check(site, locale, last_id)
      true -> translate(site, locale)
    end
  end

  # The job that follows knows by `last_id` which articles were sent.
  defp translate(site, locale) do
    ids = News.untranslated_ids(site, locale)

    Repo.transaction(fn ->
      TranslateArticles.enqueue_all(ids, locale)

      %{site_id: site.id, locale: locale, last_id: Enum.max(ids, fn -> 0 end)}
      |> new(schedule_in: @check_seconds)
      |> Oban.insert!()
    end)
  end

  defp check(site, locale, last_id) do
    {newer, missing} = site |> News.untranslated_ids(locale) |> Enum.split_with(&(&1 > last_id))

    if length(missing) * 10 <= News.count_site_articles(site) do
      switch_on(site, locale, newer)
    else
      {:snooze, @check_seconds}
    end
  end

  defp switch_on(site, locale, newer) do
    {:ok, _} =
      Repo.transaction(fn ->
        # In the database, as another language's job may do the same right now.
        Repo.update_all(from(s in Site, where: s.id == ^site.id),
          push: [translation_locales: locale]
        )

        News.touch_translations(site, locale)
        TranslateArticles.enqueue_all(newer, locale)

        for c <- Sites.list_categories(site),
            do: TranslateHeadlineKeywords.enqueue(c, locale, backfill: true)
      end)

    HostCache.clear()
    :ok
  end
end
