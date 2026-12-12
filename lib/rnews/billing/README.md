# `lib/rnews/billing`

The connection to Stripe, which takes all payments. No card number reaches
RNews.

- `stripe.ex`: The few Stripe calls RNews needs, over raw HTTP with Req: a
  hosted Checkout Session to subscribe, a customer portal session to manage the
  subscription, a subscription lookup, and webhook signature checks.

## See it live

- [AI news site pricing](https://app.rnews1.com/#pricing): the two plans
- [a news site in 24 languages](https://www.rnews1.com/): what Enterprise makes possible
