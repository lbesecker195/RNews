# `priv/gettext`

The texts of the interface in 32 languages, one directory each. Articles are
translated separately, and are in the database.

- `default.pot`: The dashboard's texts in English.
- `errors.pot`: Form errors in English.
- `site.pot`: The news sites' texts in English.

`site` is for news sites, `errors` for form errors, `default` for the dashboard.
After adding texts, run `mix gettext.extract --merge` and translate `site.po` in
each language.

## See it live

- [news in many languages](https://www.rnews1.com/): with a language switcher on every page
- [multilingual publishing platform](https://app.rnews1.com/): pick your languages
