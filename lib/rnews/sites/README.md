# `lib/rnews/sites`

News sites, their categories and their domains.

- `category.ex`: A section of a news site, defined by one or more keywords and
  an optional description of what it covers.
- `domain_check.ex`: Checks that a customer's domain is a CNAME for its site's
  own subdomain.
- `headline_keyword.ex`: One search phrase shown above a category's headlines,
  in one language.
- `host_cache.ex`: A short-lived ETS cache from request host to site, so serving
  a news site does not cost a database query per request just to find out which
  site it is.
- `site.ex`: A customer's news site.

## See it live

- [build a news website](https://app.rnews1.com/users/register): create a site
- [a news site with 12 categories](https://www.rnews1.com/): our own
