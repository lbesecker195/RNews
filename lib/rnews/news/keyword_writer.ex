defmodule RNews.News.KeywordWriter do
  @moduledoc """
  The Claude call that gives each tag the search keyword that its page is
  for, such as "How Bitcoin Mining Works" for "Bitcoin". A young site cannot
  rank for "Bitcoin" itself. The keyword names the page's address and its
  guide (`RNews.News.GuideWriter`).

  Claude judges which searches are easier to rank for. Nothing here measures it.
  """

  alias RNews.{LLM, Slug}

  @system """
  You are the search editor of a young news site. Each of its topics has one \
  page, with a 2,000-word guide to the topic and all the site's stories about \
  it. The topic's name alone, such as "Bitcoin", is too hard to rank for: \
  encyclopedias, official sites and famous publishers hold the first page. \
  Choose for each topic the keyword that its page should rank for instead: \
  still broad, but with less competition.

  The keyword is a search that many people make:

  - In the words they type, as a phrase someone would say: "Causes of \
  Inflation", "How Congress Passes Laws", "Types of Black Holes", "Bitcoin \
  Price Cycles", "How Sports Teams Make Money". Never a pile of nouns, such as \
  "Inflation Causes Factors" or "Movie Genres History Origins", and never with \
  an empty word at the end, such as "Basics", "Overview", "Guide" or "Explained".
  - Three to six words, with the topic's name in them, in the form people \
  search for: "Fed", "NFL", "EV".
  - Broad. It is about the topic as a whole, and a guide that answers it \
  explains the topic. For Canada, "How Canada's Government Works" would do, \
  but not "Canada Mental Health Services". For Bitcoin, "How Bitcoin Gets Its \
  Value" would do, but not "Bitcoin Hardware Wallet Reset".
  - Easier than the topic's name: a question or an angle for which the answers \
  out there are scattered, thin or old. Not one that an official site, \
  encyclopedia, shop, app or live data page answers at once.
  - From someone who wants to understand: how it works, what drives it, who \
  runs it, why it matters, its types, rules, risks, effects or history. Not \
  from someone who wants to buy, sign up, watch, download, find a job, or see \
  a live price, score or schedule.
  - True for years. No year or current event, and not about who holds an \
  office now or what one law or product says now.
  - Fair. About a person, it is about their work and public role, never \
  crimes, court cases, health, family, money or faith. On health, money and \
  law it asks for an explanation, not for advice. On conflicts, politics and \
  religion it takes no side.
  - In title capitals, without punctuation at the end.

  Give each topic the angle that suits it best, so that the keywords differ \
  in form. No two may be ones that the same search would find, so topics that \
  are close need different angles. None may be the name of another topic. You \
  are told which keywords are taken.

  For each topic, first write four keywords that differ, then choose: the one \
  that the most people search for, among those that a young site could rank for.
  """

  @schema %{
    type: "object",
    additionalProperties: false,
    required: ["topics"],
    properties: %{
      topics: %{
        type: "array",
        items: %{
          type: "object",
          additionalProperties: false,
          required: ["number", "ideas", "keyword"],
          properties: %{
            number: %{type: "integer"},
            ideas: %{type: "array", items: %{type: "string"}},
            keyword: %{type: "string"}
          }
        }
      }
    }
  }

  # A page keeps its address for good, so this is worth a better model.
  @options [model: "claude-opus-5-5", effort: "high"]

  @doc """
  Chooses a keyword for each of `tags`, as `{id, name}`. `taken` lists those
  that other tags have. Returns `{:ok, %{id => keywords}}`, with the chosen one
  first and then those that came close.
  """
  def choose(tags, taken) do
    topics =
      tags
      |> Enum.with_index(1)
      |> Enum.map_join("\n", fn {{_id, name}, n} -> "#{n}. #{name}" end)

    taken = if taken == [], do: "(none yet)", else: Enum.join(taken, "\n")
    prompt = "Keywords that are taken:\n#{taken}\n\nTopics:\n#{topics}"

    with {:ok, %{"topics" => answers}} <- LLM.json(@system, prompt, @schema, @options) do
      by_number =
        Map.new(answers, fn answer ->
          keywords = Enum.map([answer["keyword"] | answer["ideas"]], &clean/1)
          {answer["number"], keywords |> Enum.filter(&usable?/1) |> Enum.uniq()}
        end)

      {:ok,
       for {{id, _name}, n} <- Enum.with_index(tags, 1),
           keywords = by_number[n],
           into: %{} do
         {id, keywords}
       end}
    end
  end

  defp clean(keyword),
    do: keyword |> String.replace(~r/\s+/, " ") |> String.trim() |> String.trim_trailing("?")

  defp usable?(keyword) do
    words = keyword |> String.split() |> length()

    words in 2..7 and String.length(keyword) <= 60 and Slug.slugify(keyword) != "" and
      not (keyword =~ ~r/(?<!\d)(19|20)\d\d(?!\d)/)
  end
end
