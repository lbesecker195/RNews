defmodule RNews.Repo.Migrations.CreateApiSpending do
  use Ecto.Migration

  def change do
    # What each call to Claude cost, in dollars. A batch has its expected cost
    # until it is done.
    create table(:api_spendings) do
      add :cost, :float, null: false
      add :batch_id, :text

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create index(:api_spendings, [:inserted_at])
    create unique_index(:api_spendings, [:batch_id])

    # The credit left at some times, in dollars. Without an amount it is not
    # known.
    create table(:api_balances) do
      add :amount, :float

      timestamps(type: :utc_datetime_usec, updated_at: false)
    end
  end
end
