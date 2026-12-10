defmodule RNews.Repo.Migrations.UniqueVerifiedCustomDomains do
  use Ecto.Migration

  # Several sites may *claim* a domain; only the one whose CNAME proves it
  # owns the domain gets verified, and only verified domains must be unique.
  def change do
    drop unique_index(:sites, [:custom_domain])
    create index(:sites, [:custom_domain])

    create unique_index(:sites, [:custom_domain],
             where: "domain_verified_at IS NOT NULL",
             name: :sites_verified_custom_domain_index
           )
  end
end
