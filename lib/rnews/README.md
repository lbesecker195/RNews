# `lib/rnews`

What the app does: accounts, billing, sites, and writing and translating the
news.

- `accounts.ex`: Sign-up, log-in by emailed link or password, and account
  settings.
- `application.ex`: Starts the app's processes.
- `billing.ex`: The plans, what each includes, and who may publish.
- `budget.ex`: Decides what the Claude credit goes to: the news of the day first,
  and backfill only with credit to spare.
- `index_now.ex`: Tells search engines about new and changed articles through
  IndexNow.
- `llm.ex`: A small client for the Claude Messages API (`POST /v1/messages`) and
  its half-price Message Batches (`POST /v1/messages/batches`).
- `locales.ex`: The languages a news site is published in.
- `mailer.ex`: Sends the emails.
- `news.ex`: Generated articles and their translations.
- `release.ex`: Migrates the database and shows the Claude credit in production,
  where Mix is not installed.
- `repo.ex`: The PostgreSQL database.
- `sites.ex`: News sites and their categories.
- `slug.ex`: Turns arbitrary text into a URL-safe, lowercase slug.

`accounts`, `billing`, `budget`, `news`, `sites` and `workers` hold the parts of each.

## See it live

- [AI newsroom for your business](https://app.rnews1.com/): the service this code runs
- [independent news coverage](https://www.rnews1.com/): articles it has written
- [business news and analysis](https://www.rnews1.com/category/business): one category of them
