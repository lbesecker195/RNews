defmodule RNews.Repo.Migrations.AddDailyStartToSites do
  use Ecto.Migration

  def change do
    alter table(:sites) do
      add :daily_start, :time
      add :time_zone, :string, null: false, default: "Etc/UTC"
    end
  end
end
