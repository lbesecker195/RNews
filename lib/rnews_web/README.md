# `lib/rnews_web`

Everything on the web: the dashboard, the JSON API and the news sites
themselves.

- `cache_body_reader.ex`: Keeps the raw request body of the Stripe webhook so
  its signature can be checked.
- `endpoint.ex`: Where requests come in: static files, then news sites, then the
  dashboard.
- `format.ex`: Small display helpers for the dashboard.
- `gettext.ex`: The translated interface texts in `priv/gettext`.
- `router.ex`: The dashboard host's routes: home page, accounts, billing,
  webhook and `/api/v1`.
- `site_dispatch.ex`: Routes a request to a customer's news site when its host
  is a site subdomain (`acme.<sites_domain>`) or a custom domain CNAMEd to us
  (`news.example.com`).
- `site_router.ex`: Routes for customers' public news sites.
- `telemetry.ex`: Metrics for Phoenix LiveDashboard.
- `user_auth.ex`: Signs people in and out, and guards the pages that need an
  account.

A request for a news site goes to `site_router.ex`; every other goes to
`router.ex`.

## See it live

- [news website dashboard](https://app.rnews1.com/): served by `router.ex`
- [multilingual news website](https://www.rnews1.com/): served by `site_router.ex`
