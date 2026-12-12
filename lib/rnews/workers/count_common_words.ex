defmodule RNews.Workers.CountCommonWords do
  @moduledoc """
  Counts every site's common words (`RNews.News.CommonWords`) again once a
  week. Runs daily (Oban cron), which also picks up new sites and languages.
  """
  use Oban.Worker, queue: :default, max_attempts: 1

  import Ecto.Query, warn: false

  alias RNews.News.CommonWords
  alias RNews.{Repo, Sites}
  alias RNews.Sites.Site

  @days 7

  @impl Oban.Worker
  def perform(_job) do
    since = DateTime.add(DateTime.utc_now(), -@days, :day)

    fresh =
      from(w in CommonWords, where: w.updated_at > ^since, select: {w.site_id, w.locale})
      |> Repo.all()
      |> MapSet.new()

    for site <- Repo.all(Site),
        locale <- Sites.locales(site),
        {site.id, locale} not in fresh,
        do: CommonWords.refresh(site.id, locale)

    :ok
  end
end
