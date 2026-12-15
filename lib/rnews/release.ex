defmodule RNews.Release do
  @moduledoc """
  Used for executing DB release tasks when run in production without Mix
  installed.
  """
  @app :rnews

  def migrate do
    load_app()

    for repo <- repos() do
      {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :up, all: true))
    end
  end

  def rollback(repo, version) do
    load_app()
    {:ok, _, _} = Ecto.Migrator.with_repo(repo, &Ecto.Migrator.run(&1, :down, to: version))
  end

  @doc """
  Prints what is left of the Claude credit and what it has to cover
  (`RNews.Budget`). Given an `amount`, first notes that this many dollars are
  left. `deploy/credit.sh` runs it.
  """
  def credit(amount \\ nil) do
    load_app()

    {:ok, _, _} =
      Ecto.Migrator.with_repo(RNews.Repo, fn _repo ->
        if amount, do: RNews.Budget.set_balance(amount)
        IO.puts(RNews.Budget.report())
      end)
  end

  @doc """
  Gives the site with this slug the guides written by hand in a directory of
  Markdown files (`RNews.News.GuideFile`), each on the page of its tag. Run
  it again after changing a file: its translations are written again.
  """
  def pin_guides(site_slug, dir) do
    load_app()

    {:ok, _, _} =
      Ecto.Migrator.with_repo(RNews.Repo, fn repo ->
        site = repo.get_by!(RNews.Sites.Site, slug: site_slug)

        for file <- dir |> Path.join("*.md") |> Path.wildcard() |> Enum.sort() do
          result =
            with {:ok, guide} <- file |> File.read!() |> RNews.News.GuideFile.parse(),
                 do: RNews.News.Tags.pin(site, guide)

          case result do
            {:ok, tag} -> IO.puts("#{Path.basename(file)}: /#{tag.slug}")
            {:error, reason} -> IO.puts("#{Path.basename(file)}: #{inspect(reason)}")
          end
        end
      end)
  end

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    # Many platforms require SSL when connecting to the database
    Application.ensure_all_started(:ssl)
    Application.ensure_loaded(@app)
  end
end
