defmodule RNews.Repo.Migrations.AddBillingToUsers do
  use Ecto.Migration

  def change do
    alter table(:users) do
      add :stripe_customer_id, :string
      add :subscription_id, :string
      add :subscription_status, :string
      add :current_period_end, :utc_datetime
      add :billing_exempt, :boolean, null: false, default: false
    end

    create unique_index(:users, [:stripe_customer_id])
  end
end
