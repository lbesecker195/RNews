# `test/rnews/news/article_reader`

Tests of the crawler in real Chrome. `mix test` leaves them out; run them with
`mix test --only crawler`.

- `puppeteer_test.exs`: The crawler, against local HTML files in real Chrome.

## See it live

- [researched news articles](https://www.rnews1.com/): what the crawler reads for
- [news automation tool](https://app.rnews1.com/): the product
