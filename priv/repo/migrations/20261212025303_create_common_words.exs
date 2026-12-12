defmodule RNews.Repo.Migrations.CreateCommonWords do
  use Ecto.Migration

  def change do
    create table(:common_words, primary_key: false) do
      add :site_id, references(:sites, on_delete: :delete_all), primary_key: true
      add :locale, :text, primary_key: true
      add :words, {:array, :text}, null: false
      add :pairs, {:array, :text}, null: false

      timestamps(type: :utc_datetime, inserted_at: false)
    end
  end
end
