# `lib/rnews_web/live/guide_live`

The pages for guides written by hand: evergreen articles, each on its own topic
page of a news site.

- `form.ex`: Write, import, edit or remove a guide. The text is in a WYSIWYG
  editor (`assets/js/guide_editor.js`); saving puts it live in English and has
  Claude translate it.
- `index.ex`: A site's guides, with their addresses and how far their
  translations are.
- `markdown.ex`: Moves a guide's text between the Markdown it is kept in and
  the editor: HTML to load, and the editor's JSON back to Markdown.

## See it live

- [write evergreen guides for your news site](https://app.rnews1.com/users/log-in): log in to see the editor
- [a topic page with its guide](https://www.rnews1.com/how-ai-agents-work): where a guide is shown
