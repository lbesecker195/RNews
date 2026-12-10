defmodule RNews.Repo.Migrations.CreateStoryRejections do
  use Ecto.Migration

  def change do
    create table(:story_rejections) do
      add :category_id, references(:categories, on_delete: :delete_all), null: false
      add :google_news_id, :text, null: false
      add :title, :text
      add :reason, :text

      timestamps(type: :utc_datetime, updated_at: false)
    end

    create unique_index(:story_rejections, [:category_id, :google_news_id])
    create index(:story_rejections, [:inserted_at])
  end
end
