defmodule RNews.Repo.Migrations.CreateNewsTables do
  use Ecto.Migration

  def change do
    create table(:sites) do
      add :user_id, references(:users, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :slug, :string, null: false
      add :tagline, :string
      add :custom_domain, :string
      add :domain_verified_at, :utc_datetime
      add :accent_color, :string, null: false, default: "#b91c1c"
      add :logo_url, :string
      add :header_links, {:array, :map}, null: false, default: []
      add :translation_locales, {:array, :string}, null: false, default: []

      timestamps(type: :utc_datetime)
    end

    create index(:sites, [:user_id])
    create unique_index(:sites, [:slug])
    create unique_index(:sites, [:custom_domain])

    create table(:categories) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :name, :string, null: false
      add :slug, :string, null: false
      add :keywords, {:array, :string}, null: false, default: []
      add :lookback_hours, :integer, null: false, default: 24
      add :interval_hours, :integer, null: false, default: 6
      add :enabled, :boolean, null: false, default: true
      add :position, :integer, null: false, default: 0
      add :name_translations, :map, null: false, default: %{}
      add :next_run_at, :utc_datetime
      add :last_run_at, :utc_datetime
      add :last_status, :string
      add :last_error, :text

      timestamps(type: :utc_datetime)
    end

    create unique_index(:categories, [:site_id, :slug])
    create index(:categories, [:enabled, :next_run_at])

    create table(:articles) do
      add :site_id, references(:sites, on_delete: :delete_all), null: false
      add :category_id, references(:categories, on_delete: :delete_all), null: false
      add :slug, :string, null: false
      add :title, :text, null: false
      add :summary, :text, null: false
      add :body, :text, null: false
      add :word_count, :integer, null: false, default: 0
      add :facts, {:array, :text}, null: false, default: []
      add :source_url, :text
      add :source_title, :text
      add :source_name, :string
      add :source_published_at, :utc_datetime
      add :google_news_id, :text
      add :coverage_count, :integer, null: false, default: 1
      add :engagement_score, :float, null: false, default: 0.0
      add :published_at, :utc_datetime, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:articles, [:site_id, :slug])
    create index(:articles, [:site_id, :published_at])
    create index(:articles, [:category_id, :published_at])
    create unique_index(:articles, [:category_id, :google_news_id])

    create table(:article_translations) do
      add :article_id, references(:articles, on_delete: :delete_all), null: false
      add :locale, :string, null: false
      add :title, :text, null: false
      add :summary, :text, null: false
      add :body, :text, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:article_translations, [:article_id, :locale])
  end
end
