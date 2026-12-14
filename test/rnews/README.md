# `test/rnews`

Tests of what the app does.

- `accounts_test.exs`: Sign-up, log-in and settings.
- `billing_test.exs`: Plans, their limits, and Stripe's events.
- `budget_test.exs`: What the Claude credit goes to, and how much is left.
- `index_now_test.exs`: Which pages are sent to search engines, and when.
- `llm_test.exs`: Calls to Claude and what happens when they fail.
- `sites_test.exs`: Sites, languages, custom domains and categories.

## See it live

- [US politics and policy news](https://www.rnews1.com/category/usa): articles made by this code
- [subscription plans for publishers](https://app.rnews1.com/#pricing): limits that `billing_test.exs` checks
