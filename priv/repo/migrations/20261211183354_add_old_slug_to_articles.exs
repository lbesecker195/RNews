defmodule RNews.Repo.Migrations.AddOldSlugToArticles do
  use Ecto.Migration

  # Slugs lose their random ending. The old one stays, to redirect from.
  def up do
    alter table(:articles) do
      add :old_slug, :string
    end

    create index(:articles, [:site_id, :old_slug])
    flush()

    # Where two would become the same, only the first one changes.
    execute """
    UPDATE articles SET old_slug = articles.slug, slug = short.slug
    FROM (
      SELECT id, slug, row_number() OVER (PARTITION BY site_id, slug ORDER BY id) AS n
      FROM (
        SELECT id, site_id, regexp_replace(slug, '-[a-z2-7]{7}$', '') AS slug FROM articles
      ) AS every
    ) AS short
    WHERE short.id = articles.id AND short.n = 1 AND short.slug <> articles.slug
    """
  end

  def down do
    execute "UPDATE articles SET slug = old_slug WHERE old_slug IS NOT NULL"

    alter table(:articles) do
      remove :old_slug
    end
  end
end
