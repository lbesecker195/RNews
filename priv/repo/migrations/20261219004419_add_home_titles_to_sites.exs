defmodule RNews.Repo.Migrations.AddHomeTitlesToSites do
  use Ecto.Migration

  def change do
    alter table(:sites) do
      add :home_titles, :map, null: false, default: %{}
    end
  end
end
