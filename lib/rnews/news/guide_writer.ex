defmodule RNews.News.GuideWriter do
  @moduledoc """
  The Claude call that writes the guide on a tag's page: about 2,000 words on
  its subject that stay true for years. `RNews.News.Writer.translation_request/2`
  puts it in the other languages.
  """

  alias RNews.LLM

  # A shorter one is written again.
  @least_words 1_750

  # Better with facts than the model that writes the news, which has an
  # article to work from.
  @options [model: "claude-opus-5-5", effort: "low"]

  # The text is one string. Asked for a list of sections, Claude sometimes
  # fills it with placeholders.
  @schema %{
    type: "object",
    additionalProperties: false,
    required: ["title", "summary", "text"],
    properties: %{
      title: %{type: "string"},
      summary: %{type: "string"},
      text: %{type: "string", description: "The complete guide, about 2,000 words"}
    }
  }

  @doc """
  The Claude request for the guide to the topic `name`, which should rank for
  the search `keyword`. `stories` are some of the site's articles about the
  topic, with their `title`, `summary`, `facts` and `published_at`.
  `read/1` reads the answer.
  """
  def request(name, keyword, stories, site_name) do
    system = """
    You write the guide on a topic page of #{site_name}, an online news site. \
    Readers come to it from search engines and from news stories, to \
    understand the subject, and it stays there for years.

    The page is for people who search for "#{keyword}", and should be the best \
    answer to that search. Use those words in the title, as they are or nearly \
    so, and in the first paragraph, and answer the search directly in the \
    opening. The sections then explain it in full, along with what else \
    matters about #{name}. Elsewhere write naturally, without repeating the \
    keyword.

    Write in English:

    - title: under 70 characters. No year
    - summary: one sentence under 155 characters, used as the page description
    - text: the complete guide, about 2,000 words. First the opening, two \
    paragraphs without a heading. Then eight sections, each with a short \
    heading and three paragraphs. Every paragraph has 70 to 85 words. Put a \
    blank line between paragraphs, and each heading on a line of its own that \
    starts with "## "

    Choose the sections for this subject, as a book about it would. Their \
    headings name things from the subject, so that they would fit no other. \
    None is about misunderstandings, or how to follow the news.

    Being right matters more than anything:

    - Use what reference works agree on, and the site's reporting, which you \
    are given. If you are not sure of a number, date, name, title or quote, \
    make the point without it. Never guess, and never invent an example, study \
    or quote.
    - What you know may be out of date, and the reporting is newer. For \
    anything that can change, such as who holds an office, prices, records, \
    laws in force or the state of a conflict, use only the reporting and say \
    when it was ("In December 2026, ..."), or leave it out. Where the two \
    differ, the reporting is right.
    - The guide is about the lasting subject, not a summary of the news. Use \
    at most four things from the reporting, only those that will still matter \
    in five years. No surveys, visits, meetings, speeches or monthly figures.
    - About people and companies, keep to their public work. Leave out alleged \
    crimes, lawsuits, health, family and faith, even when the reporting has \
    them.
    - On politics, religion and conflicts, take no side, and give each main \
    view in terms its own supporters would accept.
    - Explain, but give no financial, medical or legal advice.

    Style: plain, concrete sentences, as a good reference book for general \
    readers would have. No "recently", "currently" or "today". Never mention \
    the guide, its sections, the site, "reporting" or readers: state a fact \
    from the reporting as a fact, with its date. No conclusion that repeats \
    the rest. Apart from the headings, plain text only: no Markdown, lists or \
    links.
    """

    prompt =
      "Topic: #{name}\nSearch: #{keyword}\n\nThe site's reporting:\n\n#{reporting(stories)}"

    LLM.json_request(system, prompt, @schema, @options)
  end

  defp reporting(stories) do
    Enum.map_join(stories, "\n\n", fn story ->
      facts = if story.facts == [], do: [story.summary], else: Enum.take(story.facts, 8)
      lines = Enum.map_join(facts, "\n", &"- #{&1}")
      "#{DateTime.to_date(story.published_at)}: #{story.title}\n#{lines}"
    end)
  end

  @doc """
  Reads the answer to `request/4`: `{:ok, %{title:, summary:, body:}}`. In
  `body`, blank lines separate the paragraphs, and headings start with `## `.
  """
  def read(%{"title" => title, "summary" => summary, "text" => text}) do
    body =
      text
      |> String.split(~r/\n+/, trim: true)
      |> Enum.map(&one_line/1)
      |> Enum.reject(&(&1 == ""))
      |> Enum.join("\n\n")

    guide = %{title: one_line(title), summary: one_line(summary), body: body}

    cond do
      String.length(guide.title) < 10 or String.length(guide.summary) < 40 ->
        {:error, "Claude returned a guide without a title or summary"}

      word_count(guide) < @least_words ->
        {:error, "only #{word_count(guide)} words"}

      not String.contains?(body, "\n\n## ") ->
        {:error, "Claude returned a guide without headings"}

      true ->
        {:ok, guide}
    end
  end

  defp one_line(text), do: text |> String.replace(~r/\s+/, " ") |> String.trim()

  def word_count(%{body: body}),
    do: body |> String.replace("## ", "") |> String.split(~r/\s+/, trim: true) |> length()
end
