defmodule RNews.Repo.Migrations.AddPlans do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :plan, :string, null: false, default: "standard"
    end

    alter table(:categories) do
      add :article_words, :integer, null: false, default: 500
    end
  end
end
