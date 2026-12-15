# `lib/rnews_web/live`

The dashboard, where people run their sites. Pages update by themselves while
articles are written.

- `billing_live.ex`: The account's plan: what it includes, how much of it the
  sections use, and the way to subscribe (Stripe Checkout) or manage the
  subscription (Stripe's customer portal).
- `dashboard_live.ex`: The signed-in home: the user's news sites.

`category_live`, `guide_live`, `site_live` and `user_live` hold the other pages.

## See it live

- [manage your news sites](https://app.rnews1.com/users/log-in): log in to see it
- [published with this dashboard](https://www.rnews1.com/): our own site
