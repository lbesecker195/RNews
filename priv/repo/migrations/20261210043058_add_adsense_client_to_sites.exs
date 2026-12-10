defmodule RNews.Repo.Migrations.AddAdsenseClientToSites do
  use Ecto.Migration

  def change do
    alter table(:sites) do
      add :adsense_client, :string
    end
  end
end
