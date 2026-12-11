defmodule RNews.Repo.Migrations.AddHeadlineKeywordsToCategories do
  use Ecto.Migration

  def change do
    alter table(:categories) do
      add :headline_keywords, :map, null: false, default: %{}
    end
  end
end
