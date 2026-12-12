# `priv/crawler`

The browser that reads news stories. It does not get around blocks: a page that
cannot be read is skipped. `mix crawler.setup` installs it.

- `extract.mjs`: Loads a story in headless Chrome and prints its text as JSON.
- `package-lock.json`: Their exact versions.
- `package.json`: Puppeteer and Mozilla Readability.

## See it live

- [space and astronomy news](https://www.rnews1.com/category/cosmic): stories that began here
- [AI news gathering](https://app.rnews1.com/): the product that uses it
