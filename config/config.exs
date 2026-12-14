# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :rnews, :scopes,
  user: [
    default: true,
    module: RNews.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: RNews.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :rnews,
  namespace: RNews,
  ecto_repos: [RNews.Repo],
  generators: [timestamp_type: :utc_datetime]

# Hosts. The dashboard is served on `app_host`; every news site gets
# `<slug>.<sites_domain>`, and customers CNAME their own domain to that
# subdomain. Production values come from config/runtime.exs.
config :rnews,
  app_host: "localhost",
  sites_domain: "localhost",
  public_scheme: "http",
  public_port: 4031

# Claude extracts facts, writes and translates the articles (see RNews.LLM).
# Server-side fallback is sent only to models that have it (not Haiku).
config :rnews, RNews.LLM, model: "claude-haiku-5-5"

# The plans (see RNews.Billing): Stripe keys, the price and the contact address
# for Enterprise come from the environment in config/runtime.exs.
config :rnews, RNews.Billing, articles_per_day: 10

# Sender of login and confirmation emails.
config :rnews, :mail_from, {"RNews", "contact@example.com"}

# Background jobs: the scheduler queues article generation every 5 minutes.
config :rnews, Oban,
  repo: RNews.Repo,
  queues: [default: 5, generate: 2, backfill: 2, translate: 4, tag: 1],
  plugins: [
    {Oban.Plugins.Pruner, max_age: 7 * 24 * 60 * 60},
    {Oban.Plugins.Cron,
     crontab: [
       {"*/5 * * * *", RNews.Workers.Scheduler},
       {"*/15 * * * *", RNews.Workers.SubmitIndexNow},
       # Each run does all that is missing, so one that fails is not tried again:
       # those left over would send the same work to Claude side by side.
       {"10,40 * * * *", RNews.Workers.WriteTagKeywords, max_attempts: 1},
       {"15,45 * * * *", RNews.Workers.WriteTagGuides, max_attempts: 1},
       {"20 4 * * *", RNews.Workers.CountCommonWords}
     ]},
    {Oban.Plugins.Lifeline, rescue_after: :timer.minutes(30)}
  ]

# Configure the endpoint
config :rnews, RNewsWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: RNewsWeb.ErrorHTML, json: RNewsWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: RNews.PubSub,
  live_view: [signing_salt: "Gm+1+cRF"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :rnews, RNews.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  rnews: [
    args:
      ~w(js/app.js js/site.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.0",
  rnews: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
