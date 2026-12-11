defmodule RNews.Repo.Migrations.CreateArticleLinks do
  use Ecto.Migration

  def change do
    create table(:article_links, primary_key: false) do
      add :article_id, references(:articles, on_delete: :delete_all), primary_key: true
      add :target_id, references(:articles, on_delete: :delete_all), primary_key: true
      add :score, :float, null: false
      add :terms, {:array, :text}, null: false, default: []
    end

    create index(:article_links, [:target_id])
  end
end
