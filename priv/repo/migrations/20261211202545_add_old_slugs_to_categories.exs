defmodule RNews.Repo.Migrations.AddOldSlugsToCategories do
  use Ecto.Migration

  def change do
    alter table(:categories) do
      # Earlier slugs, newest first: their pages redirect to the current one.
      add :old_slugs, {:array, :string}, null: false, default: []
    end
  end
end
