# `lib/rnews/budget`

The two tables behind `RNews.Budget`, which decides what the Claude credit goes
to: the news of the day first, and older articles only with credit to spare.

- `balance.ex`: The credit that was left at some time.
- `spending.ex`: What a call to Claude, or a batch of them, cost.

## See it live

- [today's world news](https://www.rnews1.com/): the daily articles that go first
- [automated news publishing](https://app.rnews1.com/): the service this budget keeps going
