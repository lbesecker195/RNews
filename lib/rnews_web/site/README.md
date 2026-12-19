# `lib/rnews_web/site`

The public news sites. These pages have no session, no forms and no `app.js`, so
they load fast and work on any domain.

- `api_controller.ex`: The article API on a news site's own host.
- `feed_controller.ex`: The RSS feeds of a news site and of each of its
  categories, in every language.
- `hero_image.ex`: The picture at the top of an article, or of the guide on a
  tag's page.
- `hindi_host.ex`: Sends an older Hindi site's address, `hindi.rnews1.com`, to the
  Hindi edition, or to the category its address or search is about.
- `interlinks.ex`: Places links in an article's text, about ten of them: half to
  related articles, and half to the guides on the pages of tags.
- `missing_page.ex`: Where a reader goes from an address the site has no page
  for: the category the address names, or the front page when it names none.
- `page_controller.ex`: The pages of a news site.
- `page_html.ex`: Templates for the public news sites.
- `paths.ex`: Locale-aware paths for the public news sites (checked against
  `RNewsWeb.SiteRouter`).
- `powered_by.ex`: The anchor text of the "Powered by" link in every news site's
  footer, ours included: one text for home pages, a topical one for each section
  of our own sites, and for other pages one of the 566 keywords in
  `priv/powered_by_keywords.csv`, the same on every load of a page.
- `sitemap_controller.ex`: What a news site has for search engines: robots.txt,
  its sitemaps, with one of the last two days' news, and the key that lets
  `RNews.IndexNow` send its new pages.
- `xml.ex`: What the sitemaps and feeds share.

## See it live

- [international news today](https://www.rnews1.com/category/international): a category page
- [how Bitcoin gets its value](https://www.rnews1.com/how-bitcoin-gets-its-value): a guide with its stories
- [news sitemap](https://www.rnews1.com/sitemap.xml): every page, for search engines
- [news site on your domain](https://app.rnews1.com/): get one
