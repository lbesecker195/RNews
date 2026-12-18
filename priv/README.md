# `priv`

Files the app needs that are not code: the crawler, translations, database and
public files.

- `paywalled_sites.txt`: the news sites that want a subscription, which
  `RNews.News.Paywall` keeps out of the search for stories. Add a domain here to
  stop using it.
- `powered_by_keywords.csv`: the 566 anchor texts of the "Powered by" link
  at the foot of news site pages other than home pages and our own sections,
  each with a guess at its monthly searches. `RNewsWeb.Site.PoweredBy` reads the first column when it compiles.

## See it live

- [news in your language](https://www.rnews1.com/): translated with `gettext`
- [translated news publishing](https://app.rnews1.com/): the same for your site
