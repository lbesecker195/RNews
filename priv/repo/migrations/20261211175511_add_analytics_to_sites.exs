defmodule RNews.Repo.Migrations.AddAnalyticsToSites do
  use Ecto.Migration

  def change do
    alter table(:sites) do
      add :ga4_id, :string
      add :ssa_id, :string
    end
  end
end
