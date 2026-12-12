defmodule RNews.Repo.Migrations.CreateTags do
  use Ecto.Migration

  def change do
    create table(:tags) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :name, :text, null: false
      add :slug, :text, null: false

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:tags, [:site_id, :slug])

    create table(:article_tags, primary_key: false) do
      add :article_id, references(:articles, on_delete: :delete_all), primary_key: true
      add :tag_id, references(:tags, on_delete: :delete_all), primary_key: true
      add :position, :integer, null: false
    end

    create index(:article_tags, [:tag_id])

    # A tag's name and search phrases in one language.
    create table(:tag_keywords, primary_key: false) do
      add :tag_id, references(:tags, on_delete: :delete_all), primary_key: true
      add :locale, :text, primary_key: true
      add :name, :text, null: false
      add :phrases, {:array, :text}, null: false

      timestamps(type: :utc_datetime, inserted_at: false)
    end

    alter table(:articles) do
      add :tagged_at, :utc_datetime
    end
  end
end
