import Config

# config/runtime.exs is executed for all environments, including
# during releases. It is executed after compilation and before the
# system starts, so it is typically used to load production configuration
# and secrets from environment variables or elsewhere. Do not define
# any compile-time configuration in here, as it won't be applied.
# The block below contains prod specific runtime configuration.

# ## Using releases
#
# If you use `mix release`, you need to explicitly enable the server
# by passing the PHX_SERVER=true when you start it:
#
#     PHX_SERVER=true bin/rnews start
#
# Alternatively, you can use `mix phx.gen.release` to generate a `bin/server`
# script that automatically sets the env var above.
if System.get_env("PHX_SERVER") do
  config :rnews, RNewsWeb.Endpoint, server: true
end

config :rnews, RNewsWeb.Endpoint, http: [port: String.to_integer(System.get_env("PORT", "4031"))]

if config_env() != :test do
  config :rnews, RNews.LLM,
    api_key: System.get_env("ANTHROPIC_API_KEY"),
    model: System.get_env("RNEWS_LLM_MODEL", "claude-haiku-5-5")

  # Billing is off (no subscribe button, and only billing_exempt accounts
  # publish) until STRIPE_SECRET_KEY and STRIPE_PRICE_ID are set.
  optional_int = fn name ->
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> String.to_integer(value)
    end
  end

  config :rnews, RNews.Billing,
    secret_key: System.get_env("STRIPE_SECRET_KEY"),
    webhook_secret: System.get_env("STRIPE_WEBHOOK_SECRET"),
    price_id: System.get_env("STRIPE_PRICE_ID"),
    portal_configuration: System.get_env("STRIPE_PORTAL_CONFIGURATION"),
    trial_days: optional_int.("STRIPE_TRIAL_DAYS"),
    price_label: System.get_env("RNEWS_PRICE_LABEL"),
    articles_per_day: optional_int.("RNEWS_ARTICLES_PER_DAY") || 10,
    enterprise_articles_per_day: optional_int.("RNEWS_ENTERPRISE_ARTICLES_PER_DAY") || 100,
    enterprise_contact: System.get_env("RNEWS_ENTERPRISE_CONTACT")

  # Claude credit: how much comes each month, in dollars, and on which day.
  config :rnews, RNews.Budget,
    monthly_credit: optional_int.("RNEWS_MONTHLY_CREDIT"),
    credit_day: optional_int.("RNEWS_CREDIT_DAY")

  # SeriouslySimpleAnalytics on the dashboard's host. News sites have their own.
  config :rnews, :ssa_id, System.get_env("RNEWS_SSA_ID")
end

if config_env() == :prod do
  database_url =
    System.get_env("DATABASE_URL") ||
      raise """
      environment variable DATABASE_URL is missing.
      For example: ecto://USER:PASS@HOST/DATABASE
      """

  maybe_ipv6 = if System.get_env("ECTO_IPV6") in ~w(true 1), do: [:inet6], else: []

  config :rnews, RNews.Repo,
    # ssl: true,
    url: database_url,
    pool_size: String.to_integer(System.get_env("POOL_SIZE") || "10"),
    # For machines with several cores, consider starting multiple pools of `pool_size`
    # pool_count: 4,
    socket_options: maybe_ipv6

  # The secret key base is used to sign/encrypt cookies and other secrets.
  # A default value is used in config/dev.exs and config/test.exs but you
  # want to use a different value for prod and you most likely don't want
  # to check this value into version control, so we use an environment
  # variable instead.
  secret_key_base =
    System.get_env("SECRET_KEY_BASE") ||
      raise """
      environment variable SECRET_KEY_BASE is missing.
      You can generate one by calling: mix phx.gen.secret
      """

  host = System.get_env("PHX_HOST") || "example.com"
  sites_domain = System.get_env("SITES_DOMAIN") || host

  config :rnews,
    app_host: host,
    sites_domain: sites_domain,
    public_scheme: "https",
    public_port: nil

  config :rnews, :dns_cluster_query, System.get_env("DNS_CLUSTER_QUERY")

  # Behind a reverse proxy set BIND_IP=127.0.0.1 so only the proxy can reach
  # the app. By default it listens on every interface.
  ip =
    case System.get_env("BIND_IP") do
      nil ->
        {0, 0, 0, 0, 0, 0, 0, 0}

      address ->
        {:ok, ip} = address |> String.to_charlist() |> :inet.parse_address()
        ip
    end

  config :rnews, RNewsWeb.Endpoint,
    url: [host: host, port: 443, scheme: "https"],
    http: [ip: ip],
    secret_key_base: secret_key_base

  # Login and confirmation emails go through a Mailgun-compatible API: Mailgun
  # itself, or Agent Email List (MAILGUN_API_BASE=https://ai.agentemaillist.com).
  # Without MAILGUN_API_KEY they are only written to the log, which keeps
  # sign-ups closed because nobody can confirm an account.
  if api_key = System.get_env("MAILGUN_API_KEY") do
    config :rnews, RNews.Mailer,
      adapter: Swoosh.Adapters.Mailgun,
      api_key: api_key,
      domain: System.fetch_env!("MAILGUN_DOMAIN"),
      base_url:
        String.trim_trailing(System.get_env("MAILGUN_API_BASE", "https://api.mailgun.net"), "/") <>
          "/v3"
  else
    config :rnews, RNews.Mailer, adapter: Swoosh.Adapters.Logger, level: :info
  end

  # MAIL_FROM="RNews1 <accounts@mail.rnews1.com>"
  with from when is_binary(from) <- System.get_env("MAIL_FROM") do
    case Regex.run(~r/^\s*(.*?)\s*<([^>]+)>\s*$/, from) do
      [_, name, address] -> config :rnews, :mail_from, {name, address}
      nil -> config :rnews, :mail_from, {"RNews", String.trim(from)}
    end
  end

  # ## SSL Support
  #
  # To get SSL working, you will need to add the `https` key
  # to your endpoint configuration:
  #
  #     config :rnews, RNewsWeb.Endpoint,
  #       https: [
  #         ...,
  #         port: 443,
  #         cipher_suite: :strong,
  #         keyfile: System.get_env("SOME_APP_SSL_KEY_PATH"),
  #         certfile: System.get_env("SOME_APP_SSL_CERT_PATH")
  #       ]
  #
  # The `cipher_suite` is set to `:strong` to support only the
  # latest and more secure SSL ciphers. This means old browsers
  # and clients may not be supported. You can set it to
  # `:compatible` for wider support.
  #
  # `:keyfile` and `:certfile` expect an absolute path to the key
  # and cert in disk or a relative path inside priv, for example
  # "priv/ssl/server.key". For all supported SSL configuration
  # options, see https://plug.hexdocs.pm/Plug.SSL.html#configure/1
  #
  # We also recommend setting `force_ssl` in your config/prod.exs,
  # ensuring no data is ever sent via http, always redirecting to https:
  #
  #     config :rnews, RNewsWeb.Endpoint,
  #       force_ssl: [hsts: true]
  #
  # Check `Plug.SSL` for all available options in `force_ssl`.

  # ## Configuring the mailer
  #
  # In production you need to configure the mailer to use a different adapter.
  # Here is an example configuration for Mailgun:
  #
  #     config :rnews, RNews.Mailer,
  #       adapter: Swoosh.Adapters.Mailgun,
  #       api_key: System.get_env("MAILGUN_API_KEY"),
  #       domain: System.get_env("MAILGUN_DOMAIN")
  #
  # Most non-SMTP adapters require an API client. Swoosh supports Req, Hackney,
  # and Finch out-of-the-box. This configuration is typically done at
  # compile-time in your config/prod.exs:
  #
  #     config :swoosh, :api_client, Swoosh.ApiClient.Req
  #
  # See https://swoosh.hexdocs.pm/Swoosh.html#module-installation for details.
end
