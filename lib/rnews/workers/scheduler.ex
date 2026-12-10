defmodule RNews.Workers.Scheduler do
  @moduledoc """
  Runs every few minutes (Oban cron). Queues a generation job for every
  enabled category whose interval has elapsed, then re-checks DNS for
  custom domains that are waiting to go live.
  """
  use Oban.Worker, queue: :default, max_attempts: 1

  alias RNews.Workers.GenerateArticle

  @impl Oban.Worker
  def perform(_job) do
    {:ok, due} = RNews.Sites.claim_due_categories()
    Enum.each(due, &GenerateArticle.enqueue/1)
    RNews.Sites.verify_pending_domains()
    RNews.News.prune_rejections()
    :ok
  end
end
