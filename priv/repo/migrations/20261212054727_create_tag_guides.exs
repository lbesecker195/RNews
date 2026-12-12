defmodule RNews.Repo.Migrations.CreateTagGuides do
  use Ecto.Migration

  def change do
    alter table(:tags) do
      # The search its page should rank for, which names the page's address.
      add :page_keyword, :text
      add :old_slugs, {:array, :text}, null: false, default: []
    end

    # The guide on a tag's page in one language. Without a body it is still to
    # be written, and `tries` have failed.
    create table(:tag_guides, primary_key: false) do
      add :tag_id, references(:tags, on_delete: :delete_all), primary_key: true
      add :locale, :text, primary_key: true
      add :title, :text
      add :summary, :text
      add :body, :text
      add :names, {:array, :text}, null: false, default: []
      add :tries, :integer, null: false, default: 0

      timestamps(type: :utc_datetime)
    end
  end
end
