defmodule RNews.Repo.Migrations.AddIndexnowAtToSites do
  use Ecto.Migration

  def change do
    alter table(:sites) do
      add :indexnow_at, :utc_datetime
    end
  end
end
