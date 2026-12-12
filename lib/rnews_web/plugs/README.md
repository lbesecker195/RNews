# `lib/rnews_web/plugs`

Steps that requests go through.

- `cors.ex`: Lets any origin read the public article JSON, so customers can
  embed their headlines in other sites and apps.

## See it live

- [embed live headlines](https://www.rnews1.com/api/categories/sports/articles?limit=3): JSON that any website may read
- [headlines for your app](https://app.rnews1.com/): comes with every plan
