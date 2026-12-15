defmodule RNews.Repo.Migrations.AddPinnedToTags do
  use Ecto.Migration

  # A pinned tag's guide was written by hand, and its page does not wait for articles.
  def change do
    alter table(:tags) do
      add :pinned, :boolean, null: false, default: false
    end
  end
end
