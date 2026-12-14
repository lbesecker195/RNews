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

  defp repos do
    Application.fetch_env!(@app, :ecto_repos)
  end

  defp load_app do
    # Many platforms require SSL when connecting to the database
    Application.ensure_all_started(:ssl)
    Application.ensure_loaded(@app)
  end
end
