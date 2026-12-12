import Config

# Only in tests, remove the complexity from the password hashing algorithm
config :bcrypt_elixir, :log_rounds, 1

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :rnews, RNews.Repo,
  username: System.get_env("PGUSER") || System.get_env("USER"),
  password: System.get_env("PGPASSWORD"),
  hostname: "localhost",
  database: "rnews_test#{System.get_env("MIX_TEST_PARTITION")}",
  pool: Ecto.Adapters.SQL.Sandbox,
  pool_size: System.schedulers_online() * 2

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :rnews, RNewsWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "h6m87wrdtleYk0rztiRYPvYC1rEvPmSpviz5Dc5Zv/SRo+5uoYG+94dydvMHBT1U",
  server: false

# In test we don't send emails
config :rnews, RNews.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Never touch the network or run jobs on their own in tests.
config :rnews, Oban, testing: :manual

config :rnews, RNews.Billing,
  secret_key: "sk_test_rnews",
  webhook_secret: "whsec_rnews_test",
  price_id: "price_rnews_test",
  price_label: "$29 a month",
  enterprise_contact: "enterprise@example.com",
  articles_per_day: 10,
  req_options: [plug: {Req.Test, RNews.Billing.Stripe}, retry: false]

config :rnews, RNews.LLM,
  api_key: "test-key",
  req_options: [plug: {Req.Test, RNews.LLM}, retry: false]

config :rnews, RNews.IndexNow,
  enabled: true,
  req_options: [plug: {Req.Test, RNews.IndexNow}, retry: false]

config :rnews, :google_news_req_options, plug: {Req.Test, RNews.News.GoogleNews}, retry: false
config :rnews, :dns_resolver, RNews.FakeDNS
config :rnews, :article_reader, RNews.FakeArticleReader
config :rnews, :host_cache_ttl, 0
config :rnews, :ssa_id, "acct_dashboard1"
