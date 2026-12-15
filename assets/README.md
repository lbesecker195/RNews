# `assets`

The CSS and JavaScript behind the dashboard and every news site. `mix
assets.build` turns them into `priv/static/assets`.

- `package.json`, `package-lock.json`: The npm packages that `app.js` bundles:
  Tiptap, for the dashboard's guide editor. `mix assets.setup` installs them.
- `tsconfig.json`: Lets editors complete LiveView's JavaScript.

## See it live

- [a fast multilingual news site](https://www.rnews1.com/): pages styled by this CSS, with almost no JavaScript
- [news website builder](https://app.rnews1.com/): the dashboard that uses both
