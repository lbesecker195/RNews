# `lib/rnews/workers`

Jobs that run in the background, through Oban: most run on a schedule, or after
another has finished.

- `add_language.ex`: Adds a language to a site that already has articles: has
  those translated first, then switches the language on.
- `backfill_articles.ex`: Fills a category with articles about past news: one
  article per day, going back from yesterday, until `target` of them are dated
  before `before`. `catch_up/3` does only the days from one date to another.
- `count_common_words.ex`: Counts every site's common words
  (`RNews.News.CommonWords`) again once a week.
- `generate_article.ex`: Writes one new article for a category.
- `link_article.ex`: Links an article to related ones on its site.
- `scheduler.ex`: Runs every few minutes: queues the categories that are due,
  and re-checks DNS for new custom domains.
- `submit_index_now.ex`: Sends every site's new and changed articles to search
  engines.
- `tag_articles.ex`: Gives a site's new articles their tags (`RNews.News.Tags`),
  some at a time.
- `translate_articles.ex`: Translates articles through Claude's Message Batches
  API, which costs half the normal price.
- `translate_category.ex`: Translates a category's name for the menu of every
  language edition.
- `translate_headline_keywords.ex`: Translates a category's English search
  phrases into one language, in the same order, so an article's phrase there
  translates its English one.
- `write_headline_keywords.ex`: Writes the thousand English search phrases shown
  above a category's headlines, then queues their translation into each of its
  site's languages (`RNews.Workers.TranslateHeadlineKeywords`).
- `write_tag_guides.ex`: Gives every tag page (`RNews.News.Tags`) its keyword,
  then its guide in each language of its site.
- `write_tag_keywords.ex`: Writes the name and search phrases of every tag that
  is ready for its page (`RNews.News.Tags`), in each language of its site.

## See it live

- [news updated every day](https://www.rnews1.com/): kept going by these jobs
- [scheduled news publishing](https://app.rnews1.com/): set how often each section publishes
