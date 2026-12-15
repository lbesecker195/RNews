defmodule RNews.News.TagWriter do
  @moduledoc """
  The Claude calls behind tags: `tag_articles/2` chooses the tags of articles,
  and `keywords_request/3` asks for the search phrases that link to a tag's
  page in one language.
  """

  alias RNews.{LLM, Locales}
  alias RNews.News.{Article, Phrase}

  @max_tags 10
  @phrases 50
  # With fewer, links to the tag would repeat themselves too much.
  @min_phrases 20

  @tags_system """
  You are the tag editor of a news site. A tag is a subject the site keeps \
  writing about. It has a page with every story about it, which readers come \
  back to for years. Give each article 6 to 10 tags.

  Reuse the site's tags. You are given all of them, with the number of articles \
  each has. When one fits, use it exactly as it is written, rather than a new \
  one that means nearly the same: with "Electric Vehicles" in the list, never \
  add "EVs", "Electric Cars" or "EV Market". Add a new tag only for a subject \
  that the article is clearly about, that no tag in the list covers, and that \
  many other stories will be about. The same goes for tags you add for one \
  article and could use for the next.

  Each tag is:

  - evergreen: a person, company, organization, country, sport, industry, field, \
  technology or lasting issue, such as "Bitcoin", "NATO", "Interest Rates" or \
  "Climate Change". Never one event, date, number, deal or report: not \
  "Bitcoin Price Drop", "December Rate Cut" or "NATO Brussels Meeting"
  - something the article is about, not just mentions
  - one to three words, in English, with title capitals, in its best-known \
  form: "Artificial Intelligence", "Donald Trump", "Federal Reserve"
  - a subject readers would follow: not "Announcement", "Officials", "Growth", \
  "News" or "Government Agencies"

  Put the tag that says most about the article first. Start with its specific \
  subjects and end with the broad ones they belong to, so that a story about \
  Ethereum has "Ethereum", then "Cryptocurrency". Every article has broad \
  subjects, so most of its tags should be ones that many articles share.
  """

  @tags_schema %{
    type: "object",
    additionalProperties: false,
    required: ["articles"],
    properties: %{
      articles: %{
        type: "array",
        items: %{
          type: "object",
          additionalProperties: false,
          required: ["number", "tags"],
          properties: %{
            number: %{type: "integer"},
            tags: %{type: "array", items: %{type: "string"}}
          }
        }
      }
    }
  }

  @doc """
  Chooses tags for `articles`. `existing` is the site's tags, as
  `{name, number of articles}`. Returns `{:ok, %{article id => names}}`, which
  leaves out any article that Claude did.
  """
  def tag_articles(articles, existing) do
    list =
      if existing == [],
        do: "(none yet)",
        else: Enum.map_join(existing, "\n", fn {name, count} -> "#{name} (#{count})" end)

    stories =
      articles
      |> Enum.with_index(1)
      |> Enum.map_join("\n\n", fn {article, n} ->
        lead = article |> Article.paragraphs() |> Enum.take(4) |> Enum.join("\n")
        "Article #{n}: #{article.title}\n#{article.summary}\n#{lead}"
      end)

    prompt = "The site's tags:\n#{list}\n\n#{stories}"

    with {:ok, %{"articles" => answers}} <- LLM.json(@tags_system, prompt, @tags_schema) do
      by_number = Map.new(answers, &{&1["number"], clean_names(&1["tags"])})

      {:ok,
       for {article, n} <- Enum.with_index(articles, 1),
           names = by_number[n],
           names not in [nil, []],
           into: %{} do
         {article.id, names}
       end}
    end
  end

  defp clean_names(names) do
    names
    |> Enum.map(&String.trim/1)
    |> Enum.filter(&(RNews.Slug.slugify(&1) != "" and String.length(&1) <= 40))
    |> Enum.uniq()
    |> Enum.take(@max_tags)
  end

  @doc """
  The Claude request for a tag's name and search phrases in `locale`.
  `headlines` are some of its articles, which show what the tag means, or nil
  when it has none.
  `read_keywords/1` reads the answer.
  """
  def keywords_request(name, headlines, locale) do
    language = Locales.english_name(locale)

    schema = %{
      type: "object",
      additionalProperties: false,
      required: ["name", "phrases"],
      properties: %{
        name: %{type: "string", description: "The topic's name in #{language}."},
        phrases: %{type: "array", items: %{type: "string"}}
      }
    }

    system = """
    You write link texts for a news site, in #{language}. They all link to one \
    page, which has the site's stories about one topic. Each is a long-tail \
    keyword: what someone interested in the topic types into a search engine. \
    For the topic Bitcoin, in English: "Best Bitcoin Predictions of {year}", \
    "Is Bitcoin Still Worth Buying", "Bitcoin Price History", "How Bitcoin \
    Mining Works", "Bitcoin vs Gold", "Bitcoin News for Beginners".

    Write #{@phrases} phrases that differ as much as they can, because people \
    search for many reasons: news and analysis, forecasts, questions, \
    explanations, comparisons, advice, history, and the parts of the topic \
    people ask about most. A page of news stories should be a fair answer to \
    each, so none may promise anything else, such as live prices, books, \
    films, jobs, shops, downloads or lessons.

    Every phrase has the topic's name in it, as all of those have "Bitcoin". \
    For a long name, use the short form people search for, such as "NFL" or \
    "the Fed". A broad topic is named too: for Startups, "How Startups Raise \
    Money", not "What Is Venture Capital". It is right that they share the name. \
    It is singular or plural as the grammar needs: "Semiconductor Prices". Vary \
    the other words: no more than five phrases may end in the same one, such \
    as "Explained".

    Each phrase:

    - is natural, correct #{language}, as people who speak it would search, not \
    a translation from English, with the capitals #{language} uses in headlines
    - reads like a short headline or question, not like separate keywords. In \
    a language written without spaces, it has none between its words
    - has about three to six words
    - names the topic, so that readers know where the link leads
    - stays true for years: nothing like "today" or "this week", and nothing \
    about a current event or who holds an office now
    - says nothing about a person, company or country that may be untrue or \
    unfair. Phrases about a person are about their work and public role, never \
    crimes, court cases, health or private life
    - has no punctuation at the end

    Put the current year in about one phrase in eight, always as {year}, never \
    as a number. It changes every January, so use it only where any year fits, \
    as in "Bitcoin Forecast for {year}", never for something that happened \
    once or that does not happen every year, such as an election.

    Also give the topic's name as a #{language} newspaper would write it.
    """

    # A pinned tag may have none yet.
    prompt =
      case headlines || [] do
        [] ->
          "Topic: #{name}"

        headlines ->
          """
          Topic: #{name}

          Some of the site's stories about it, only to show which topic is meant. Do \
          not write phrases about them:
          #{Enum.map_join(headlines, "\n", &"- #{&1}")}
          """
      end

    LLM.json_request(system, prompt, schema, max_tokens: 16_000)
  end

  @doc "Reads the answer to `keywords_request/3`: `{:ok, %{name:, phrases:}}`."
  def read_keywords(%{"name" => name, "phrases" => phrases}) do
    phrases =
      phrases
      # A year written as a number is one of a past event.
      |> Enum.reject(&(&1 =~ ~r/(?<!\d)(19|20)\d\d(?!\d)/))
      |> Enum.map(&Phrase.clean/1)
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq_by(&String.downcase/1)
      |> Enum.take(@phrases)

    if String.trim(name) == "" or length(phrases) < @min_phrases,
      do: {:error, "Claude wrote only #{length(phrases)} usable phrases"},
      else: {:ok, %{name: String.trim(name), phrases: phrases}}
  end
end
