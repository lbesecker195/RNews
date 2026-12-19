# `lib/rnews/news`

Finding a story, reading it, and writing, translating, linking and tagging the
article.

- `archive_import.ex`: Brings the articles of the older RNews1 app into a site,
  so they are served, linked and measured like the site's own.
- `article.ex`: An original article written from the facts of one Google News
  story.
- `article_link.ex`: A link from one article to a related one.
- `article_reader.ex`: Reads the text of a published news article from the web.
- `article_tag.ex`: One tag of one article.
- `article_translation.ex`: One article rendered in one of the translation
  locales.
- `common_words.ex`: What a site's articles show about how a language is
  written: the words that many articles use, and so say little about any of
  them, and the pairs of words that belong together, such as "Supreme Court".
- `credits.ex`: Finds where an article says which news outlet its story came
  from, which ours do not.
- `engagement.ex`: Turns a Google News search into stories and picks which to
  write about: the least engaging of the top 10 on-topic stories.
- `generator.ex`: Writes one new article for a category, from the search to the
  saved article.
- `google_news.ex`: Searches the public Google News RSS feed.
- `guide_file.ex`: Reads a guide written by hand from a Markdown file with
  front matter.
- `guide_writer.ex`: The Claude call that writes the guide on a tag's page:
  about 2,000 words on its subject that stay true for years.
- `keyword_writer.ex`: The Claude call that gives each tag the search keyword
  that its page is for, such as "How Bitcoin Mining Works" for "Bitcoin".
- `links.ex`: Finds which of a site's articles should link to each other.
- `paywall.ex`: The subscription sites whose stories are never opened, from
  `priv/paywalled_sites.txt`.
- `phrase.ex`: Search phrases written by Claude, such as "Best Bitcoin
  Predictions of {year}", which links use as their text.
- `repeats.ex`: Finds the articles a site already has about a story it is about
  to cover.
- `story_rejection.ex`: A Google News item a category turned down: its page
  could not be read, or Claude found it off-topic, not a full news report or
  nothing new.
- `tag.ex`: A lasting subject of a site's articles, such as "Bitcoin" or "NATO",
  with a page of its own.
- `tag_guide.ex`: The guide on a tag's page in one language, of about 2,000
  words.
- `tag_keywords.ex`: A tag in one language: its name, and the long-tail search
  phrases that links to its page use instead.
- `tag_names.ex`: What texts call a tag: its name, and the short form that its
  search phrases use instead, such as "Fed" for "Federal Reserve".
- `tag_writer.ex`: The Claude calls behind tags: `tag_articles/2` chooses the
  tags of articles, and `keywords_request/3` asks for the search phrases that
  link to a tag's page in one language.
- `tags.ex`: A site's tags: the lasting subjects of its articles, such as
  "Bitcoin" or "NATO", each with a page of its stories.
- `words.ex`: Splits text into words in any language, for
  `RNews.News.CommonWords` and `RNewsWeb.Site.Interlinks`.
- `writer.ex`: The Claude calls that turn a crawled news article into a
  translated, original article.

The main README tells the whole story under "How an article is made".

## See it live

- [latest world headlines](https://www.rnews1.com/): articles written by this code
- [guide to how AI agents work](https://www.rnews1.com/how-ai-agents-work): a tag's guide, from `guide_writer.ex`
- [AI and chip news](https://www.rnews1.com/category/ai): a category it fills
- [automated article writing](https://app.rnews1.com/): the same for your topics
