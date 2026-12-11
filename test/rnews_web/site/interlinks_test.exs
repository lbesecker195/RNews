defmodule RNewsWeb.Site.InterlinksTest do
  use ExUnit.Case, async: true

  alias RNewsWeb.Site.Interlinks

  defp article(title), do: %{title: title}

  # Shows links as [text] and "Read also" lines as + title.
  defp show(paragraphs, links) do
    for block <- Interlinks.blocks(paragraphs, links) do
      case block do
        {:paragraph, parts} ->
          Enum.map_join(parts, fn
            {text, _article} -> "[#{text}]"
            text -> text
          end)

        {:heading, text} ->
          "# " <> text

        {:list, tag, items} ->
          "#{tag}: " <> Enum.join(items, " | ")

        {:read_also, article} ->
          "+ " <> article.title
      end
    end
  end

  test "links the longest phrase shared with the headline" do
    links = [{article("Brian Halligan Returns as HubSpot CEO"), ["halligan", "hubspot"]}]

    assert show(["HubSpot grew.", "Founder Brian Halligan said so."], links) ==
             ["HubSpot grew.", "Founder [Brian Halligan] said so."]
  end

  test "puts one link in a paragraph and links each article once" do
    links = [
      {article("HubSpot raises prices"), ["hubspot"]},
      {article("Salesforce cuts jobs"), ["salesforce"]}
    ]

    assert show(["HubSpot and Salesforce.", "Salesforce and HubSpot."], links) ==
             ["[HubSpot] and Salesforce.", "[Salesforce] and HubSpot."]
  end

  test "does not use the same words for two links" do
    links = [
      {article("HubSpot raises prices"), ["hubspot"]},
      {article("HubSpot cuts jobs"), ["hubspot"]}
    ]

    assert show(["HubSpot grew.", "HubSpot shrank."], links) ==
             ["[HubSpot] grew.", "HubSpot shrank.", "+ HubSpot cuts jobs"]
  end

  test "does not link common words, or phrases that cross punctuation" do
    links = [{article("The chief of Boise State takes over"), ["boise"]}]

    assert show(["The chief of state. Boise, state."], links) ==
             ["The chief of state. [Boise], state."]

    assert show(["The chief of state."], links) ==
             ["The chief of state.", "+ The chief of Boise State takes over"]
  end

  test "does not link one short word, unless it is initials" do
    links = [{article("The deal NASA wants"), ["deal", "nasa"]}]

    assert show(["They want a deal."], links) == ["They want a deal.", "+ The deal NASA wants"]
    assert show(["It asked NASA."], links) == ["It asked [NASA]."]
  end

  test "an article that is only a little like this one gets a line of its own" do
    links = [{article("Critical infrastructure law passes"), []}]

    assert show(["It protects critical infrastructure."], links) ==
             ["It protects critical infrastructure.", "+ Critical infrastructure law passes"]
  end

  test "spreads the lines through the text and stops at two" do
    links = for n <- 1..4, do: {article("Story #{n}"), []}

    assert show(~w(a b c d e f g h), links) ==
             ["a", "b", "c", "+ Story 1", "d", "e", "f", "+ Story 2", "g", "h"]
  end

  test "links at most ten phrases in the text" do
    words = ~w(Alpha Bravo Charlie Delta Eagle Foxtrot Gamma Hotel India Juliet Kayak)
    links = for word <- words, do: {article(word), [String.downcase(word)]}
    {first, rest} = words |> Enum.take(10) |> Enum.map(&"[#{&1}]") |> Enum.split(3)

    # The eleventh gets a "Read also" line, after the third paragraph.
    assert show(words, links) == first ++ ["+ Kayak"] ++ rest ++ ["Kayak"]
  end

  test "keeps headings and lists, and links only paragraphs" do
    links = [{article("HubSpot raises prices"), ["hubspot"]}, {article("Story two"), []}]

    text = [
      "## HubSpot news",
      "- HubSpot one\n- two",
      "1. three\n2) four",
      "HubSpot grew.",
      "b",
      "c"
    ]

    # The "Read also" line goes after the third paragraph, not the third block.
    assert show(text, links) ==
             ["# HubSpot news", "ul: HubSpot one | two", "ol: three | four"] ++
               ["[HubSpot] grew.", "b", "c", "+ Story two"]
  end

  test "works in other languages" do
    links = [{article("Sube el precio de la computación cuántica"), ["quantum"]}]

    assert show(["La computación cuántica avanza."], links) ==
             ["La [computación cuántica] avanza."]

    links = [{article("米国、サプライチェーンを守る法律"), ["supply"]}]
    assert show(["電気のサプライチェーンは長い。"], links) == ["電気の[サプライチェーン]は長い。"]

    links = [{article("هجوم على البنية التحتية في لندن"), ["attack"]}]
    assert show(["قال إن البنية التحتية قديمة."], links) == ["قال إن [البنية التحتية] قديمة."]
  end

  test "an article with nothing related stays as it is" do
    assert show(["One.", "Two."], []) == ["One.", "Two."]
  end
end
