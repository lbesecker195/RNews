defmodule RNewsWeb.Site.InterlinksTest do
  use ExUnit.Case, async: true

  alias RNewsWeb.Site.Interlinks

  @filler ~w(the of and a to in it on for with is was that its by from said he who)

  # The common words of a language, the commonest first, and its pairs.
  defp common(words \\ @filler, pairs \\ []),
    do: %{words: words |> Enum.with_index() |> Map.new(), pairs: MapSet.new(pairs)}

  defp links(titles, score \\ 0.2),
    do: for(title <- titles, do: link(title, score, ~U[2026-12-01 00:00:00Z]))

  defp link(title, score, date),
    do: %{article: %{title: title, published_at: date}, score: score}

  # The guide to a tag with these names.
  defp guide([name | _] = names, own? \\ true),
    do: %{article: %{tag: String.downcase(name), title: name}, names: names, own?: own?}

  defp guide_links(text, guides, common \\ common()) do
    for {:paragraph, parts} <- Interlinks.blocks(List.wrap(text), [], common, guides),
        {text, %{tag: _, title: title}} <- parts,
        do: {text, title}
  end

  # Shows links as [text] and "Read also" lines as + title.
  defp show(paragraphs, links, common \\ common(), guides \\ []) do
    for block <- Interlinks.blocks(paragraphs, links, common, guides) do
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

  # Which of these articles gets the only link there is room for.
  defp linked(links) do
    blocks = Interlinks.blocks(["It is the Acme robot factory that grew."], links, common())
    [title] = for {:paragraph, parts} <- blocks, {_text, article} <- parts, do: article.title
    title
  end

  test "prefers the newest article, then the next newest" do
    [old, newer, newest] =
      for {name, day} <- [{"Dance", 1}, {"Sing", 2}, {"Jump", 3}],
          do:
            link(
              "Acme Robots #{name}",
              0.2,
              DateTime.new!(Date.new!(2026, 12, day), ~T[00:00:00])
            )

    for links <- [[old, newer, newest], [newest, old, newer]] do
      assert linked(links) == "Acme Robots Jump"
      assert linked(links -- [newest]) == "Acme Robots Sing"
      # The lines go to the newest of the others.
      assert show(["It is the Acme robot factory that grew.", "b", "c"], links) |> List.last() ==
               "+ Acme Robots Dance"
    end

    # Of two from the same time, the more alike.
    assert linked([old, %{old | article: %{old.article | title: "Acme Sings"}, score: 0.3}]) ==
             "Acme Sings"
  end

  test "a newer article does not replace a much closer one" do
    close = link("Acme Robots Dance", 0.3, ~U[2026-11-01 00:00:00Z])
    loose = link("Acme Robots Sing", 0.02, ~U[2026-12-01 00:00:00Z])
    assert linked([loose, close]) == "Acme Robots Dance"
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

  test "links half to news and half to guides" do
    subjects = ~w(Bitcoin Ethereum Solana Stablecoin Tether Ripple Litecoin Dogecoin)
    rivals = ~w(Denver Boston Chicago Seattle Atlanta Houston Phoenix Detroit)

    text =
      for {subject, rival} <- Enum.zip(subjects, rivals),
          do:
            "New #{subject} trading rules, which were a surprise to many, are in #{rival} city law, and they were not what it had asked for."

    news = links(for rival <- rivals, do: "#{rival} Council Meets Again")
    guides = for subject <- subjects, do: guide([subject])

    count = fn news, guides ->
      links =
        for {:paragraph, parts} <- Interlinks.blocks(text, news, common(), guides),
            {_text, target} <- parts,
            do: if(is_map_key(target, :tag), do: :guide, else: :news)

      Enum.frequencies(links)
    end

    assert count.(news, guides) == %{news: 5, guide: 5}
    # One kind has more when the other cannot have five.
    assert count.(Enum.take(news, 3), guides) == %{news: 3, guide: 7}
    assert count.(news, Enum.take(guides, 2)) == %{news: 8, guide: 2}
  end

  test "a guide is linked where the text names its tag" do
    assert guide_links("The bank raised interest rates, and it fell.", [guide(["Interest Rates"])]) ==
             [{"bank raised interest rates", "Interest Rates"}]

    # Not for half of a name, or a word that only looks alike.
    assert guide_links("They had an interest in it.", [guide(["Interest Rates"])]) == []
    assert guide_links("It is a medical centre.", [guide(["Medicaid"])]) == []
    assert guide_links("The space agency waits.", [guide(["SpaceX"])]) == []
    assert guide_links("The rules apply to parents.", [guide(["Apple"])]) == []
    text = "He said later that the prize had gone to Forest Whitaker, who was there."
    assert guide_links(text, [guide(["Forests"])]) == []
    assert guide_links("Genetic testing is here.", [guide(["Genetics"])]) != []
    assert guide_links("The economic outlook is bad.", [guide(["Economy"])]) != []
  end

  test "a guide is linked where the text uses the tag's short form" do
    fed = guide(["Federal Reserve", "fed"])
    assert [{"next Fed rate decision", _}] = guide_links("The next Fed rate decision.", [fed])
    assert guide_links("They fed the birds.", [fed]) == []

    # An everyday word is no name.
    who = guide(["World Health Organization", "who"])
    assert guide_links("It was Anna, who won.", [who]) == []
  end

  test "an everyday word does not stand for a tag that the article lacks" do
    common = update_in(common().words, &Map.merge(&1, %{"history" => 300, "economic" => 300}))
    text = "It was the best season in league history, they say."
    assert guide_links(text, [guide(["History"], false)], common) == []
    assert guide_links(text, [guide(["History"], true)], common) != []

    # Nor when it is part of another name.
    text = "He spoke at the World Economic Forum, they say, and then went home by train."
    assert guide_links(text, [guide(["Economy"], true)], common) == []
  end

  test "an article with nothing related stays as it is" do
    assert show(["One.", "Two."], []) == ["One.", "Two."]
  end
end
