defmodule RNewsWeb.Site.InterlinksTest do
  use ExUnit.Case, async: true

  alias RNewsWeb.Site.Interlinks

  @filler ~w(the of and a to in it on for with is was that its by from said he who)

  # The common words of a language, the commonest first, and its pairs.
  defp common(words \\ @filler, pairs \\ []),
    do: %{words: words |> Enum.with_index() |> Map.new(), pairs: MapSet.new(pairs)}

  defp links(titles, score \\ 0.2),
    do: for(title <- titles, do: %{article: %{title: title}, score: score, newer?: false})

  # Shows links as [text] and "Read also" lines as + title.
  defp show(paragraphs, links, common \\ common()) do
    for block <- Interlinks.blocks(paragraphs, links, common) do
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

  test "links the phrase of three to five words around what a headline shares" do
    assert show(
             ["The sanctions on Iranian oil shipping companies and the banks."],
             links(["Iranian Network Loses Ships"])
           ) == ["The sanctions on [Iranian oil shipping companies] and the banks."]
  end

  test "a phrase does not cross punctuation or split a name" do
    assert show(["He called Boise, the city of rain."], links(["Boise Wins"])) ==
             ["He [called Boise], the city of rain."]

    assert show(["It was the former mayor Anna Lee Smith who said it."], links(["Smith Resigns"])) ==
             ["It was the [former mayor Anna Lee Smith] who said it."]
  end

  test "prefers what is said to who said it" do
    text = ["Rutte said NATO is a defensive alliance that will not cower."]

    assert show(text, links(["Washington Floats NATO Pathway"])) ==
             ["Rutte said [NATO is a defensive alliance] that will not cower."]
  end

  test "a phrase does not split a pair of words that belong together" do
    text = ["Judges of a lower supreme court ruling"]
    links = links(["Ruling on Judges Expected"])

    assert show(text, links, common(@filler, ["supreme court"])) ==
             ["Judges of a [lower supreme court ruling]"]

    # It can start with a common word that is part of a pair.
    links = links(["York Marathon Grows"])
    common = common(["new" | @filler], ["new york"])

    assert show(["It was the New York marathon that grew."], links, common) ==
             ["It was the [New York marathon] that grew."]
  end

  test "links about ten phrases, at most three in a paragraph, and each article once" do
    names = ~w(Alpha Bravo Charlie Delta Eagle Foxtrot Gamma Hotel India Juliet Kayak Lima)
    links = links(Enum.map(names, &"#{&1} Wins"))

    text =
      for names <- Enum.chunk_every(names, 4),
          do: Enum.map_join(names, " ", &"They said that the big #{&1} company is for it.")

    blocks = Interlinks.blocks(text, links, common())
    linked = for {:paragraph, parts} <- blocks, do: for({_text, article} <- parts, do: article)

    assert Enum.map(linked, &length/1) == [3, 3, 3]
    assert linked |> Enum.concat() |> Enum.uniq() |> length() == 9

    # The same text and articles always give the same links.
    assert Interlinks.blocks(text, links, common()) == blocks

    text = Enum.flat_map(text, &String.split(&1, ". "))
    linked = for {:paragraph, parts} <- Interlinks.blocks(text, links, common()), do: parts
    assert linked |> Enum.concat() |> Enum.count(&is_tuple/1) == 10
    assert Enum.all?(Interlinks.blocks(text, links, common()), &match?({:paragraph, _}, &1))
  end

  test "prefers the more alike article, and the newer one" do
    text = ["It is the Acme robot factory that grew."]
    [one, other] = links(["Acme Robots Dance", "Acme Robots Sing"])

    assert show(text, [one, %{other | score: 0.3}]) |> List.last() == "+ Acme Robots Dance"
    assert show(text, [one, %{other | newer?: true}]) |> List.last() == "+ Acme Robots Dance"
    assert show(text, [%{one | newer?: true}, other]) |> List.last() == "+ Acme Robots Sing"
  end

  test "one plain word is not enough for articles that are hardly alike" do
    text = ["It was a question of framework and money."]

    assert show(text, links(["A Framework for Dogs"], 0.05)) ==
             text ++ ["+ A Framework for Dogs"]

    assert ["It was a [question of framework] and money."] =
             show(text, links(["A Framework for Dogs"], 0.2))
  end

  test "does not link common words" do
    links = links(["The Company Grows"])
    text = ["It is the company that said it."]
    others = for n <- 1..150, do: "common#{n}"

    assert show(text, links, common(@filler ++ others ++ ["company"])) ==
             text ++ ["+ The Company Grows"]
  end

  test "spreads the lines through the text and stops at two" do
    assert show(~w(a b c d e f g h), links(for n <- 1..4, do: "Story #{n}")) ==
             ["a", "b", "c", "+ Story 1", "d", "e", "f", "+ Story 2", "g", "h"]
  end

  test "keeps headings and lists, and links only paragraphs" do
    text = [
      "## HubSpot news",
      "- HubSpot one\n- two",
      "1. three\n2) four",
      "It was the HubSpot price list.",
      "b",
      "c"
    ]

    # The "Read also" line goes after the third paragraph, not the third block.
    assert show(text, links(["HubSpot Raises Prices", "Story two"])) ==
             ["# HubSpot news", "ul: HubSpot one | two", "ol: three | four"] ++
               ["It was the [HubSpot price list].", "b", "c", "+ Story two"]
  end

  test "works in other languages" do
    spanish = common(~w(la de el y en los que))

    assert show(
             ["Los avances de la computación cuántica europea en el laboratorio."],
             links(["Sube el precio de la computación cuántica"]),
             spanish
           ) == ["Los avances de la [computación cuántica europea] en el laboratorio."]

    # Another form of the same word.
    assert show(
             ["Банки и крупные компании России в этом году."],
             links(["Россия меняет правила"]),
             common(~w(и в этом году))
           ) == ["Банки и [крупные компании России] в этом году."]

    assert show(["電気のサプライチェーンは長い。"], links(["米国、サプライチェーンを守る法律"])) ==
             ["電気の[サプライチェーン]は長い。"]

    assert show(["他们在讨论哈勃望远镜的图像。"], links(["哈勃望远镜拍摄星系"])) ==
             ["他们在[讨论哈勃望远镜]的图像。"]

    assert show(
             ["قال إن البنية التحتية القديمة في لندن."],
             links(["هجوم على البنية التحتية"]),
             common(~w(قال إن في على))
           ) == ["قال إن [البنية التحتية القديمة] في لندن."]
  end

  test "an article with nothing related stays as it is" do
    assert show(["One.", "Two."], []) == ["One.", "Two."]
  end
end
