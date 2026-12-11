defmodule RNews.Repo.Migrations.MoveHeadlineKeywordsToATable do
  use Ecto.Migration

  # A category has a thousand phrases in each language now, too many to load
  # with it on every page, so they get a table of their own.
  def up do
    create table(:headline_keywords) do
      add :category_id, references(:categories, on_delete: :delete_all), null: false
      add :locale, :string, null: false
      add :position, :integer, null: false
      add :phrase, :string, null: false
    end

    create unique_index(:headline_keywords, [:category_id, :locale, :position])

    execute """
    INSERT INTO headline_keywords (category_id, locale, position, phrase)
    SELECT c.id, k.key, p.n - 1, p.phrase
    FROM categories c,
         jsonb_each(c.headline_keywords) AS k,
         jsonb_array_elements_text(k.value) WITH ORDINALITY AS p(phrase, n)
    WHERE jsonb_typeof(k.value) = 'array'
    """

    alter table(:categories) do
      remove :headline_keywords
    end
  end

  def down do
    alter table(:categories) do
      add :headline_keywords, :map, default: %{}, null: false
    end

    flush()

    execute """
    UPDATE categories c SET headline_keywords = l.keywords
    FROM (
      SELECT category_id, jsonb_object_agg(locale, phrases) AS keywords
      FROM (
        SELECT category_id, locale, jsonb_agg(phrase ORDER BY position) AS phrases
        FROM headline_keywords GROUP BY category_id, locale
      ) per_locale
      GROUP BY category_id
    ) l
    WHERE l.category_id = c.id
    """

    drop table(:headline_keywords)
  end
end
