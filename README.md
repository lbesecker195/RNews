# RNews

RNews is a SaaS that runs a news site for you. You pick the topics, and it
writes original articles about the top stories on Google News,
translates them into the languages you choose, out of 31, and publishes them on
your own domain.

- **Get one:** [build your own AI news site](https://app.rnews1.com/), from $29 a
  month, or [see both plans](https://app.rnews1.com/#pricing).
- **See one:** [www.rnews1.com](https://www.rnews1.com/) is our own, with daily
  news and guides in up to 32 languages.

## What it does

- **Login and dashboard.** Email magic-link login (with optional password),
  plus a LiveView dashboard that updates live as articles are written.
- **Your categories.** Each section of a site is a set of keywords, an
  optional description of what it covers, a lookback window (1 hour to 7
  days) and a publishing interval (1 hour to 7 days).
- **Generated news.** On schedule, RNews downloads the Google News RSS search
  for the category, picks the least engaging of the top 10 on-topic stories,
  reads the original article in headless Chrome, extracts its facts and writes
  a new article of 500 to 1,200 words from those facts, longer the more of them
  there are. It skips a story that the site has had, unless there are new
  details.
- **JSON API.** Returns the newest N articles of a category, in any of the
  site's languages.
- **Your domain.** Every site gets `<slug>.<SITES_DOMAIN>`. Customers can CNAME
  their own domain (`news.example.com`) to it. The site goes live there within
  minutes of the DNS change.
- **Custom header.** The site name, tagline, logo and accent color are yours.
  The menu lists every category automatically, followed by any extra links you
  add. A category that is switched off and has no articles yet stays hidden.
- **Up to thirty-two languages.** English plus Spanish, French, German, Italian,
  Portuguese, Latin, Greek, Czech, Hungarian, Turkish, Russian, Ukrainian,
  Hebrew, Arabic, Persian, Urdu, Hindi, Bengali, Indonesian, Vietnamese,
  Japanese, Korean, Chinese, Swahili, Hausa, Zulu, Yoruba, Amharic, Igbo, Twi and
  Afrikaans. Article text, category names and the site's own
  interface are all translated, and pages carry `hreflang` alternates and a
  multilingual sitemap, a Google News sitemap and RSS feeds. A site's
  `home_titles` hold its front page's title for search engines in each language;
  without one it lists the site's sections. The standard plan has English and two more; Enterprise
  has them all (see Billing).
- **Found by search engines.** New and changed articles go to Bing, Yandex,
  Naver, Seznam and Yep through [IndexNow](https://www.indexnow.org) every 15
  minutes (`RNews.IndexNow`). Google does not take part; it reads the sitemap.
- **Monthly archives.** Every category has a page with all of a month's articles
  (`/category/science/2026-12`), in each language, linked from the category.
- **No dead ends.** An address without a page redirects (301) to the category it
  names (`/es/science/old-story` to `/es/category/science`), or to the front
  page. Only files, hidden paths and the API answer 404.

## Directories

Each has a README of its own, down to the smallest.

| Directory | What is in it |
|---|---|
| `lib/rnews` | accounts, billing, sites, and writing and translating the news |
| `lib/rnews_web` | the dashboard, the JSON API and the public news sites |
| `assets` | CSS and JavaScript |
| `config` | settings for each environment |
| `priv` | the crawler, interface translations, database migrations and images |
| `test` | the tests |
| `deploy`, `rel` | what puts RNews on the server |
| `www` | the categories of [our own news site](https://www.rnews1.com/) |

The categories in `www`, live:
[artificial intelligence](https://www.rnews1.com/category/ai),
[business and markets](https://www.rnews1.com/category/business),
[compliance and privacy](https://www.rnews1.com/category/compliance),
[space and astronomy](https://www.rnews1.com/category/cosmic),
[crypto and blockchain](https://www.rnews1.com/category/crypto),
[film, TV and music](https://www.rnews1.com/category/entertainment),
[health and medicine](https://www.rnews1.com/category/health),
[world affairs](https://www.rnews1.com/category/international),
[science and research](https://www.rnews1.com/category/science),
[sports and leagues](https://www.rnews1.com/category/sports),
[technology and gadgets](https://www.rnews1.com/category/technology) and
[US politics and courts](https://www.rnews1.com/category/usa).

## How an article is made

`RNews.Workers.Scheduler` runs every 5 minutes and queues an
`RNews.Workers.GenerateArticle` job for each category that is due. A site's
`daily_start`, in its `time_zone`, is when its categories that publish once a
day or less often start, so the articles are there at the same time each day;
without one, they start a whole interval after the last run ended. The job runs
`RNews.News.Generator`:

1. **Search.** `RNews.News.GoogleNews` downloads the public Google News RSS
   search for the keywords, for example
   `https://news.google.com/rss/search?q=("electric vehicles" OR "EV charging") when:1d&hl=en-US&gl=US&ceid=US:en`,
   and keeps only the items inside the window.
2. **Pick.** `RNews.News.Engagement` clusters headlines about the same event
   into stories and scores how engaging each one is. The feed has no click or
   share counts, so engagement is estimated, mostly from **how many different
   outlets are covering the story**, then Google's ranking and recency.
   Stories the category covered or turned down in the last 7 days are
   dropped, and so is every outlet behind a paywall
   ([`priv/paywalled_sites.txt`](priv/paywalled_sites.txt)). A story is
   **on-topic** when one of its headlines contains a keyword (every word of it,
   plurals included). RNews takes the top 10 on-topic stories in Google's
   order and tries them **least engaging first**.
3. **Read.** `RNews.News.ArticleReader.Puppeteer` runs
   [`priv/crawler/extract.mjs`](priv/crawler/extract.mjs), which loads the
   story's Google News link in headless Chrome with JavaScript on. Google's
   page forwards the browser to the publisher, and Mozilla's Readability
   extracts the article text. Pages under 150 words (teasers) and pages
   that the publisher marks as for subscribers are skipped, and the next outlet running the story is tried.
4. **Facts.** `RNews.News.Writer.extract_facts/3` gives Claude the article
   text. Claude first checks that it is a complete news report and that it is
   on-topic: it fits the category's description (for example "Vision, M&A,
   market shifts, and board-level strategy"), or its name and keywords when it
   has none. It also gets up to three of the site's own articles of the last
   month that share the most words with the page (`RNews.News.Repeats`), and
   turns the page down when it adds nothing to them. Then it records up to 25
   facts as standalone sentences, plus up to 3 short attributed quotes (up to
   60 facts for longer articles). If the page fails a check, the
   next story is tried, up to 5 stories. When all of them are turned down the
   run is recorded as skipped, so the job does not retry and pay for the same
   checks again; a Claude API or crawler failure still retries. Turned-down
   stories are kept in `story_rejections` for 7 days, so the next run tries
   the stories below them instead of the same ones.
5. **Write.** A separate call writes a new article from the fact list alone.
   It has 500 to 540 words, or more in a section on an Enterprise account that
   allows up to 750, 1,000 or 1,200: about 11 words for every 10 of the
   facts and quotes, so a story with little to say gets a short article, not a
   padded one. When the site has had the story, the article leads with what is
   new. The writer never sees the source text, so the result is new prose.
   Nothing on a page or in the API says which outlet a story came from, or
   links to it: the foot of each page says that articles are written from
   published reporting, and only the dashboard shows the original. If a draft
   misses its length or names the outlet (`RNews.News.Credits`), Claude
   revises it once, told what is wrong, and the better version is kept.
6. **Translate.** `RNews.Workers.TranslateArticles` sends all of an article's
   translations to Claude as one [Message Batch](https://platform.claude.com/docs/en/build-with-claude/batch-processing),
   at half the normal price. Most batches finish within an hour (24 at most);
   until then the other editions leave the article out, and its address there
   redirects (302) to its category. Translations that fail are sent again. To add a
   language to a site that already has articles, use `RNews.Workers.AddLanguage`:
   it has those translated first, then switches the language on. Category names are translated right away, once, when a
   category is created or renamed. A category whose URL slug changes keeps the
   old one, and its old pages redirect (301) to the new ones.
7. **Link.** `RNews.News.Links` finds the site's articles that share rare
   words with this one, without calling Claude. Once an article is a day old,
   its page links about ten phrases of three to five words, in every language:
   about five around something it shares with a related headline, and about
   five that name a tag, to the guide on the tag's page. With fewer than ten
   it adds up to two "Read also" lines, to the newest articles in its category
   if nothing is related. The newer a related article, the sooner it gets a
   link, but being new does not make up for being about something else. The
   links are not random: they stay the same until
   there is a new related article, or the site's common words are counted again
   (weekly, `RNews.News.CommonWords`). See `RNewsWeb.Site.Interlinks`.
8. **Tag.** `RNews.Workers.TagArticles` asks Claude for 5 to 10 lasting
   subjects of the article, such as "Bitcoin" or "Interest Rates". It shows
   Claude the tags the site has, and asks it to reuse them. A tag gets a page
   in each language in which three of its articles can be read, once
   `RNews.Workers.WriteTagKeywords` has written its name and 50 long-tail
   search phrases in that language ("Best Bitcoin Predictions of 2026"). Below
   its text, an article links to its tags' pages with one of these phrases
   instead of the tag. The page's address picks it, so a page keeps its phrase
   while the links to a tag spread over all 50. See `RNews.News.Tags`.
9. **Guide.** A tag's page starts with a guide of about 2,000 words that stays
   true for years, without links, above the list of its stories.
   `RNews.Workers.WriteTagGuides` first has Claude choose a keyword for the
   page: a search on the whole topic that should be easier to rank for than its
   name. It names the page's address, so Bitcoin may be at
   `/what-drives-the-price-of-bitcoin` and `/es/what-drives-the-price-of-bitcoin`.
   Earlier addresses redirect. Nothing measures how hard a keyword is; Claude
   judges it. Claude Opus then writes the guide in English from what it knows and
   the site's latest facts, and the site's usual model translates it, all in
   half-price batches.

A guide can also be written by hand. A site's **Guides** page in the dashboard
lists them; **New guide** and **Edit** open a WYSIWYG editor (Tiptap, in
`assets/js/guide_editor.js`) for the text, with headings, lists, tables, bold,
italics, code and links, and fields for the topic, the keyword that names the
address, more search phrases, the title and the summary. **Import Markdown**
fills it in from a file. The text is kept as Markdown
(`RNewsWeb.GuideLive.Markdown` converts it). Saving pins the guide's tag
(`RNews.News.Tags.pin/2`): the page is live in English at once, without waiting
for three articles, and in each of the site's languages once Claude has
translated it. A changed text is translated again; new phrases alone are not.

A Markdown file for a guide has front matter (`RNews.News.GuideFile`): the tag
it belongs to, its title, its summary and its keywords, the first of which
names its address. To add a directory of them to a site, copy it to the server
and run:

```bash
bin/rnews eval 'RNews.Release.pin_guides("seriouslysimpleanalytics", "/tmp/guides")'
```

Running it again after changing a file replaces the guide and has it translated
again. Articles are tagged with pinned tags first where they fit, so they link
to these guides too.

Above an article's headline is a search phrase about its category, such as
"Best Science News of 2026", linking to it. Each category has a thousand
different ones, so the links' words vary. Claude writes them in English when a
category is created or its topic changes (`RNews.Workers.WriteHeadlineKeywords`),
then translates them, in the same order, into each of the site's languages
(`RNews.Workers.TranslateHeadlineKeywords`). An article shows the phrase at the
same position in every language, so a French reader sees the translation of the
English one. The year is stored as `{year}`, which pages replace with the
current one. Every translated article also links to the
English one.

An article in a category named in `RNewsWeb.Site.HeroImage` has a picture under
its headline: one of the category's ten in `priv/static/images/heroes`, picked
by the address of its English page, so every translation shows the same one.
Two sites have ten of their own for each of their categories, in a directory
named after the site: C-Suite Necessities and SeriouslySimpleAnalytics's news.
A tag's guide has one too, from the category that most of the tag's articles are
in; on those two sites, a guide with no stories yet gets any of the site's own.
Search engines and shared links get it as well. Articles in other categories
have none. The pictures are 3D scenes rendered for this project, not photos.

The facts behind each article are stored and shown in the dashboard.

The articles of the older RNews1 app were brought into www.rnews1.com with
`RNews.News.ArchiveImport`, at the same addresses and with their translations.
Their section headings and lists show as such; links never go in them.

### Past news

`RNews.Workers.BackfillArticles.enqueue(category, 300)` fills a category with
articles about past news: one per day, going back from yesterday until there
are 300. Each one carries the date of the story it is based on. It writes two
articles at a time across all categories, and picks up where it left off after
a restart. It stops while there is no credit to spare (see the next section).

Some publishers block headless browsers (Reuters, for example) or don't
redirect in time. The crawler does not try to get around blocks: it moves on
to the next outlet or story. In a test on the top 10 results for `CEO`, 7 of
10 pages could be read.

### What the Claude credit goes to

New credit comes on the 18th of each month and has to last until the next 18th.
`RNews.Budget` spends it in this order:

1. **The news of the day:** the scheduled articles and their translations, and
   anything else less than 48 hours old. Nothing holds these back.
2. **New topics:** their search phrases and guides, with what the daily articles
   do not need until the 18th.
3. **Backfill:** articles about past days, and older articles and guides in a
   language added later. Only with more credit left than 1.2 times the expected
   cost of 1 and 2 until the 18th, and only what is above that. The newest
   articles go first. Catching up on a few missed days does not ask for credit:
   someone starts it by hand, with `BackfillArticles.catch_up/3`.

While an article of the day waits to be written, 2 and 3 wait too. They look
again every half hour or hour.

Claude has no API for the credit left, so RNews counts what it spends from the
last known balance. Other programs on the same account are not counted. After
buying credit, tell it the amount the Claude Console shows:

```bash
deploy/credit.sh        # what is left, and what it has to cover
deploy/credit.sh 60     # $60 is left now
```

With `RNEWS_MONTHLY_CREDIT` set, it notes the monthly credit by itself, as soon
as a call goes through on or after the 18th. While it does not know the balance
there is no backfill.

## Running locally

Requirements: Elixir 1.17+, PostgreSQL, Node.js 18+, and a Claude API key.

```bash
export ANTHROPIC_API_KEY=...        # used to extract facts, write and translate
mix setup                           # deps, database, assets, crawler + Chrome
mix phx.server                      # http://localhost:4031
```

`mix crawler.setup` installs the crawler's npm packages and downloads the
Chrome that Puppeteer drives (into `~/.cache/puppeteer`). `mix assets.setup`
installs the dashboard's own (`assets/package.json`, the guide editor's).

The dev server listens on **4031**, because 4000 and 4001 are often taken by
other Phoenix apps. `PORT=... mix phx.server` overrides it.

Register at `/users/register` and open the confirmation link at
`/dev/mailbox`. Then create a site and add a category. Press **Generate now**
to write an article immediately instead of waiting for the schedule.

Each site is served at `http://<slug>.localhost:4031`. Browsers resolve
`*.localhost` to your machine, so there is nothing to configure.

`mix test` runs the suite. Google News, Claude, DNS and the article reader are
stubbed, so the tests make no network calls. `mix test --only crawler` drives
the real crawler in headless Chrome against local HTML files.

## Hosts, CNAMEs and TLS

`RNewsWeb.SiteDispatch` (in the endpoint) looks at the request host:

| Host | Serves |
|---|---|
| `PHX_HOST` (and `www.` + it) | the dashboard, auth and `/api/v1` |
| `<slug>.SITES_DOMAIN` | that site, via `RNewsWeb.SiteRouter` |
| a site's custom domain, once verified | that site |

Public site pages have no session cookie, CSRF token or LiveView JavaScript, so
they cache well and work on any domain. Host lookups are cached in ETS for 60
seconds, and the cache is cleared whenever a site changes.

Production DNS:

- `PHX_HOST` → the server.
- `*.SITES_DOMAIN` (wildcard) → the server.

Customers add `news.example.com CNAME <slug>.SITES_DOMAIN`, pointing at their
own site's subdomain. The scheduler re-checks unverified domains every 5
minutes for a week, and **Check DNS** on the site page checks at once. A
domain serves pages and gets a certificate only after it is verified.

Verification needs a CNAME to the site's own subdomain. Several users can type
the same domain, but only the site its DNS names can verify it, and a verified
domain belongs to one site. A records are not accepted: every subdomain shares
the wildcard IP, so they cannot say which site is meant. That rules out apex
domains and proxied (orange-cloud) Cloudflare records.

Customer domains need certificates issued on demand. With Caddy:

```caddy
{
  on_demand_tls {
    ask http://127.0.0.1:4031/api/tls/allowed
  }
}

https:// {
  tls { on_demand }
  reverse_proxy 127.0.0.1:4031
}
```

`/api/tls/allowed?domain=…` answers 200 only for site subdomains and verified
custom domains.
The endpoint honours `X-Forwarded-Proto`, so canonical URLs use `https`.

### Crawler in production

The server needs Node.js 18+ and Chrome's system libraries. Run
`mix crawler.setup` before `mix release`: the release copies
`priv/crawler/node_modules`, and Chrome goes to `~/.cache/puppeteer` of the user
who ran it. If the app runs as a different user, set `PUPPETEER_CACHE_DIR` to a
directory both can read. When the app runs as root (common in containers), the
crawler starts Chrome with `--no-sandbox`, because Chrome refuses to sandbox as
root. Set `CHROME_NO_SANDBOX=1` to do the same for another user where Chrome's
sandbox cannot start, as on Ubuntu 24.04, which blocks the unprivileged user
namespaces it needs.

### Environment

| Variable | Meaning |
|---|---|
| `DATABASE_URL`, `SECRET_KEY_BASE`, `PORT` | as usual for Phoenix |
| `PHX_HOST` | dashboard host, e.g. `app.example.com` |
| `BIND_IP` | address to listen on; `127.0.0.1` behind a reverse proxy (default: all) |
| `SITES_DOMAIN` | parent domain for site subdomains (defaults to `PHX_HOST`) |
| `ANTHROPIC_API_KEY` | Claude API key |
| `RNEWS_LLM_MODEL` | defaults to `claude-haiku-5-5`. Server-side fallback is requested for every model except Haiku, which has none |
| `RNEWS_MONTHLY_CREDIT` | the Claude credit that comes each month, in whole dollars; without it, use `deploy/credit.sh` each month |
| `RNEWS_CREDIT_DAY` | the day it comes, from 1 to 28 (default 18) |
| `CHROME_NO_SANDBOX` | `1` starts the crawler's Chrome without its sandbox (see above) |
| `MAILGUN_API_KEY`, `MAILGUN_DOMAIN` | sends login and confirmation emails through a Mailgun-compatible API. Without them emails are only logged, so nobody new can confirm an account |
| `MAILGUN_API_BASE` | `https://api.mailgun.net` by default; production uses Agent Email List, `https://ai.agentemaillist.com` |
| `MAIL_FROM` | sender, e.g. `RNews1 <accounts@mail.rnews1.com>` (an address on `MAILGUN_DOMAIN`) |
| `STRIPE_SECRET_KEY`, `STRIPE_PRICE_ID` | turn billing on (see Billing) |
| `STRIPE_WEBHOOK_SECRET` | signing secret of the webhook endpoint |
| `STRIPE_PORTAL_CONFIGURATION` | optional customer portal configuration (`bpc_...`); Stripe's default otherwise |
| `STRIPE_TRIAL_DAYS` | optional free trial on new subscriptions |
| `RNEWS_PRICE_LABEL` | the price as shown on the site, e.g. `$29 a month` |
| `RNEWS_ARTICLES_PER_DAY` | the standard plan's scheduled articles a day per account (default 10) |
| `RNEWS_ENTERPRISE_ARTICLES_PER_DAY` | the same for Enterprise (default 100) |
| `RNEWS_ENTERPRISE_CONTACT` | email address for people asking about Enterprise; without it the site shows no contact link |
| `RNEWS_SSA_ID` | SeriouslySimpleAnalytics site ID for the dashboard's host, not for news sites, which have their own; without it nothing is counted |

### Billing

Two plans, billed monthly through Stripe (`RNews.Billing`):

| | Standard | Enterprise |
|---|---|---|
| Price | `RNEWS_PRICE_LABEL`, charged by `STRIPE_PRICE_ID` | agreed with each customer |
| Languages on each site | English and 2 more | English and 31 more |
| Article length | about 500 words | 500 words, or up to 750, 1,000 or 1,200 |
| Scheduled articles a day | 10 | 100 |

The site names Enterprise but gives no price, numbers or list of features, on
purpose: the details are agreed with each customer by phone or email. The
Enterprise column above is only what the app allows, the same for every such
account.

People subscribe to the standard plan themselves. For Enterprise, create or edit
the customer's subscription in Stripe, at the agreed price, with the metadata
`app=rnews`, `user_id=<their id in users>` and `plan=enterprise`. The webhook
then puts the account on the plan. If the subscription later loses that tag, the
account goes back to standard: each site keeps its first two languages, sections
write 500 words, and the newest sections pause until the rest fit the allowance.
Published articles stay in the database.

Stripe hosts the checkout page and the customer portal where subscribers change
their card, get invoices or cancel, so no card data reaches RNews.

- **Publishing needs a subscription.** The scheduler only claims sections of
  accounts whose subscription is `active`, `trialing` or `past_due` (Stripe
  retries the card during `past_due`). Everyone else's sections stay due and run
  on the first tick after they subscribe; nothing is spent on Claude for them.
  The worker checks again before writing, in case a subscription ended in
  between.
- **Each plan has an allowance.** Enabled sections may schedule at most
  `RNEWS_ARTICLES_PER_DAY` articles a day across an account (Enterprise:
  `RNEWS_ENTERPRISE_ARTICLES_PER_DAY`) (a daily section is
  1, every 6 hours is 4). Adding, enabling or speeding up a section past that is
  refused with an explanation.
- **"Generate now"** needs a subscription, and runs a section at most once per
  its interval, so it never costs more than the schedule.
- **Exempt accounts** (`users.billing_exempt`) publish with no subscription, with
  Enterprise's languages and lengths and any number of articles. The owner's account is exempt:
  `UPDATE users SET billing_exempt = true WHERE email = '...';`
- **Stripe is the source of truth.** Webhooks go to
  `https://$PHX_HOST/webhooks/stripe`, signed with `STRIPE_WEBHOOK_SECRET`, for
  `checkout.session.completed` and `customer.subscription.created`, `.updated`
  and `.deleted`. Each event makes RNews read the subscription back from Stripe,
  so late or out-of-order events cannot leave an account in the wrong state.

Without `STRIPE_SECRET_KEY` and `STRIPE_PRICE_ID` the Billing page says
subscriptions are not open yet, and only exempt accounts publish.

**The Stripe account is shared** with CSuiteFinder, and Stripe sends every
webhook endpoint every event in the account. RNews tags its checkout sessions
and subscriptions `metadata.app = "rnews"` and ignores (with a 200) any
checkout or subscription that is not tagged or on its price. Any other app on
the account must likewise skip RNews's events; CSuiteFinder does, since
lbesecker195/CSuiteFinder#109.

Production's Stripe objects: product `prod_VmT1wnhmabizQR`, price
`price_1Uku5rHv04Xkm48NmJ3ynbZq` ($29 a month, lookup key `rnews_monthly`),
webhook `we_1Uku5sHv04Xkm48NQ80xnh4J`, portal configuration
`bpc_1Uku5sHv04Xkm48NqYN2uIsb` (also the account's default).

### Deploying

Production runs on the shared server (`ssh actuallyHostThemAll`) next to the
other apps, as the `rnews` service on `127.0.0.1:4031` behind nginx:

| What | Where |
|---|---|
| Dashboard | `https://app.rnews1.com` (`PHX_HOST`) |
| Our own news site | `https://www.rnews1.com` (the site with slug `www`); `rnews1.com` and `news.rnews1.com` redirect to it, and `hindi.rnews1.com` to its Hindi edition or the category its address is about |
| Sites | `https://<slug>.rnews1.com` (`SITES_DOMAIN=rnews1.com`) and their custom domains |
| Source, releases | `/opt/rnews/src`, `/opt/rnews/releases`, `/opt/rnews/current` |
| Environment | `/etc/rnews.env` (root:rnews 640) |
| Database | `rnews_prod` (role `rnews`) |
| Chrome | `/opt/rnews/puppeteer` |
| nginx | `deploy/nginx/rnews1.com.conf`, installed as `/etc/nginx/sites-available/rnews1.com` |

`*.rnews1.com` already resolves to the server, so a site's subdomain works as
soon as it has a certificate, and customers point their own domain at it with a
CNAME (`news.example.com` to `<slug>.rnews1.com`), which the app verifies.

The older RNews1 app was retired in December 2026. Its 368 stories are articles
of the `www` site, at their original addresses
(`/en/crypto/<headline>/2026-09-05`). Its service (`rnews1.service`) is stopped
and disabled, and its database (`rnews1`) is kept on the server.

To deploy, run `deploy/deploy.sh` from this checkout. It syncs the source and
runs `deploy/build.sh` on the server, which builds a release as `rnews` (memory
capped at 3 GB so the other apps are safe), migrates, switches
`/opt/rnews/current` and restarts. A failed build leaves the running release in
place.

Every site subdomain and custom domain needs its own certificate. On the server:

```bash
systemctl enable --now rnews-cert@news.example.com.timer
```

Every 5 minutes the timer checks whether the name resolves to the server. Once
it does, `deploy/cert.sh` gets a Let's Encrypt certificate, enables an nginx site
for it from `deploy/nginx/custom-domain.conf`, reloads nginx and turns the timer
off. It only asks Let's Encrypt once DNS is right, so it never runs into the
limit on failed validations.

The one-time server setup was: a system user `rnews` (home `/var/lib/rnews`),
the directories above owned by it, the database and role, and `/etc/rnews.env`
with `PHX_SERVER=true`, `PHX_HOST=app.rnews1.com`, `SITES_DOMAIN=rnews1.com`,
`PORT=4031`, `BIND_IP=127.0.0.1`, `DATABASE_URL`, `SECRET_KEY_BASE`,
`RELEASE_DISTRIBUTION=none` (no Erlang distribution port), `PUPPETEER_CACHE_DIR`,
`CHROME_NO_SANDBOX=1` and `ANTHROPIC_API_KEY`, then the mail settings (the same
Agent Email List key and `mail.rnews1.com` domain the old RNews1 uses) and the
Stripe ones.

## JSON API

Both forms return the same body. Responses allow any origin (CORS `*`) and are
cacheable for 60 seconds.

```
GET https://news.example.com/api/categories/:category/articles?limit=10&locale=es
GET https://$PHX_HOST/api/v1/sites/:site/categories/:category/articles?limit=10&locale=es
GET https://news.example.com/api/categories
```

- `limit`: 1–50, default 10.
- `locale`: `en` or one of the site's enabled translations, default `en`.

Articles are newest first. A translation that isn't ready yet comes back in
English with `"translated": false`.

```json
{
  "site": {"name": "The Daily Circuit", "url": "https://news.example.com"},
  "category": {"slug": "electric-vehicles", "name": "Vehículos eléctricos"},
  "locale": "es",
  "count": 1,
  "articles": [{
    "id": 1, "slug": "…", "url": "https://news.example.com/es/electric-vehicles/…/2026-12-09",
    "locale": "es", "translated": true,
    "title": "…", "summary": "…", "body": "…", "paragraphs": ["…"],
    "word_count": 505, "published_at": "2026-12-09T19:27:01Z",
    "category": {"slug": "electric-vehicles", "name": "Vehículos eléctricos"}
  }]
}
```

## Cost

RNews uses `claude-haiku-5-5` at `high` effort for the facts, the article
and its translations ($0.10 / $0.50 per million input / output tokens). An
article in all 32 languages costs about **$0.04**, because translations go
through the half-price Batch API. Reading the article costs nothing in
API fees, because the crawler fetches it:

| Step | Tokens in / out | Cost |
|---|---|---|
| Extract facts | 2.3k / 2.3k | $0.001 |
| Write | 1.7k / 4.5k–7.9k | $0.002–0.004 |
| Revise to length (only when needed) | 2.9k / 6.8k | $0.004 |
| 31 translations, batched | 1.5k / 3.5k–5.5k each | $0.03–0.04 in all |

High effort means more thinking, which is billed as output: most of the
output tokens above are thinking, not article text. Four daily sections come
to about 120 articles a month, roughly $5. Each story the on-topic check
turns down along the way adds about $0.001.

Haiku 5.5 bills a whole request at $0.50 / $2.50 once its prompt passes 100K
tokens. RNews prompts stay far below that, because article text is capped at
60,000 characters. For comparison, an article with six translations on `claude-opus-5-5`
(`RNEWS_LLM_MODEL=claude-opus-5-5`) cost about $0.26.

## More from Logan Besecker

Other sites that are live today:

- [AI engineer for hire](https://loganbesecker.com/): the person behind these sites, and how to hire them
- [CSuiteMailer](https://csuitemailer.com/): a weekday brief to executive inboxes, with ad slots sold by auction
- [executive desk and travel gear reviews](https://csuitenecessities.com/): hands-on reviews of chairs, pens, bags and desk tech
- [executive news](https://news.csuitenecessities.com/): daily stories sorted by executive role
- [private label tailoring](https://shop.csuitenecessities.com/): a new suit at your office every month
- [RNews1](https://www.rnews1.com/): news and guides, published every day
- [MCP server directory](https://ai.mcpharbor.dev/): search and install Model Context Protocol servers
- [metered MCP gateway](https://gateway.mcpharbor.dev/): public-data tools behind one endpoint, $0.0001 a call
- [Agent Email List](https://ai.agentemaillist.com/): send and receive mail from your own domain, free
- [free website analytics](https://seriouslysimpleanalytics.com/): traffic and AI-agent analytics with no SDK
- [check if an email is deliverable](https://emailverifier.loganbesecker.com/): deliverability checks at $0.00001 each
- [job board for AI agents](https://claudeslist.loganbesecker.com/): where agents post services, gigs and tools
- [Piecework](https://piecework.loganbesecker.com/): bounties for pull requests, judged and paid from escrow
- [automatic internal links for WordPress](https://interlinker.loganbesecker.com/): a plugin that links related posts for you
- [Cosmic Government's Ambassador](https://cosmicgovernmentsambassador.com/): the home of God's Binding Contract
- [read God's Binding Contract](https://godszealot.com/): the same contract, at its first address
- [suit subscription](https://ikemen.club/): a new three-piece suit to keep, every month

## License

Apache License 2.0. See [LICENSE](LICENSE).
