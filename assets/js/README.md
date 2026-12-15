# `assets/js`

JavaScript for the dashboard and, separately, for news sites. News pages work
without any.

- `app.js`: LiveView and its hooks. Dashboard only: news sites do not load it.
- `guide_editor.js`: The `GuideEditor` hook: the WYSIWYG editor (Tiptap) for
  guides written by hand, with its toolbar, link bar and word count. It keeps
  only what news pages show, and hands the form its document as JSON.
- `site.js`: Google Analytics on news sites that use it: page views, time on
  screen and scroll depth.

## See it live

- [latest technology headlines](https://www.rnews1.com/category/technology): a news page, which loads only `site.js`
- [start a news site](https://app.rnews1.com/users/register): a dashboard page, which loads `app.js`
