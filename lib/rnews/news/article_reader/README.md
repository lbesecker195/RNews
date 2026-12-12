# `lib/rnews/news/article_reader`

Reads a news story from its web page. Tests use another reader, so they need no
browser.

- `puppeteer.ex`: Reads articles with `priv/crawler/extract.mjs`, a Node script
  that loads each URL in headless Chrome with JavaScript on and extracts the
  article text with Mozilla's Readability.

## See it live

- [science news and discoveries](https://www.rnews1.com/category/science): stories written from what it reads
- [AI journalism software](https://app.rnews1.com/): the product around it
