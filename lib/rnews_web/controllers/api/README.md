# `lib/rnews_web/controllers/api`

The public API on the dashboard host. The main README documents it.

- `article_controller.ex`: The article API on the dashboard host, addressed by
  site slug.
- `tls_controller.ex`: Says which domains may get a certificate: those that
  belong to a news site.

## See it live

- [news API with JSON articles](https://www.rnews1.com/api/categories/technology/articles?limit=5): five technology stories as JSON
- [news categories API](https://www.rnews1.com/api/categories): a site's categories as JSON
- [news API for your site](https://app.rnews1.com/): comes with every plan
