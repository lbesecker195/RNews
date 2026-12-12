defmodule RNews.Workers.SubmitIndexNow do
  @moduledoc """
  Sends every site's new and changed articles to search engines
  (`RNews.IndexNow`). Runs every 15 minutes (Oban cron), which puts an
  article's translations in one request.
  """
  use Oban.Worker, queue: :default, max_attempts: 1

  require Logger

  alias RNews.{IndexNow, Repo}
  alias RNews.Sites.Site

  @impl Oban.Worker
  def perform(_job) do
    if IndexNow.enabled?(), do: Site |> Repo.all() |> Enum.each(&submit/1)
    :ok
  end

  defp submit(site) do
    case IndexNow.submit(site) do
      {:ok, 0} ->
        :ok

      {:ok, count} ->
        Logger.info("IndexNow: sent #{count} pages of #{site.slug}")

      {:error, reason} ->
        Logger.warning("IndexNow refused the pages of #{site.slug}: #{inspect(reason)}")
    end
  end
end
