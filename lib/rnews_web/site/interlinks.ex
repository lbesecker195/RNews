defmodule RNewsWeb.Site.Interlinks do
  @moduledoc """
  Places links to related articles in an article's text, about ten of them.

  A link goes on the phrase of three to five words around something the text
  shares with the related article's headline, such as "Iranian oil exports"
  for a story about Iran. It works on any language's text, because it compares
  the translated text with the translated headline. Related articles without a
  link in the text can get a "Read also" line instead.

  The newest of the related articles come first. How new one is counts by its
  place among them, not by its age, so the links do not change from day to day.
  The same text, related articles and common words always give the same links.

  A paragraph that starts with `## ` is a heading, and one whose lines all
  start with `- ` or `1. ` is a list. Neither gets links. Articles brought
  over from the older RNews1 have them (see `RNews.News.ArchiveImport`).
  """

  alias RNews.News.Words

  @max_inline 10
  @max_per_paragraph 3
  # Words between two links in the same paragraph.
  @apart 4
  @longest_phrase 5
  # Lines for articles without a link in the text, when that has fewer than ten.
  @max_read_also 2
  @read_also_after [2, 5]

  # A word says little when it is among this many of the commonest, as a name
  # and as another word. The very commonest only hold others together ("of").
  @common_name 230
  @common 500
  @filler 140

  @reporting ~w(said says told added reported reportedly announced according stated wrote)

  # How alike two articles are, from 0 to 1 (see `RNews.News.Links`), when one
  # plain word in common is worth a link, and when one name is.
  @alike 0.1
  @a_little_alike 0.04
  # What being alike, and being the newest of the related articles, adds to a
  # link's score. The others get less, the older they are.
  @alike_worth 40
  @newest_worth 24

  @doc """
  Splits an article into blocks to show in order:

    * `{:paragraph, parts}`, where each part is text or a `{text, article}` link
    * `{:heading, text}`
    * `{:list, :ul | :ol, items}`
    * `{:read_also, article}`, after the third and the sixth paragraph

  `related` is what `RNews.News.list_links/2` returns, and `common` what
  `RNews.News.CommonWords.get/2` does.
  """
  def blocks(paragraphs, related, common \\ %{words: %{}, pairs: MapSet.new()}) do
    blocks = paragraphs |> Enum.map(&block/1) |> Enum.with_index()
    texts = for {{:paragraph, text}, index} <- blocks, do: {index, text}
    related = rank(related)
    links = links(texts, related, common)
    linked = MapSet.new(links, & &1.article)

    read_also =
      related
      |> Enum.map(& &1.article)
      |> Enum.reject(&(&1 in linked))
      |> Enum.take(min(@max_read_also, @max_inline - length(links)))

    links = Enum.group_by(links, & &1.paragraph)

    blocks =
      Enum.map(blocks, fn
        {{:paragraph, text}, index} ->
          {index, {:paragraph, parts(text, Map.get(links, index, []))}}

        {block, index} ->
          {index, block}
      end)

    last = if texts == [], do: length(blocks) - 1, else: texts |> List.last() |> elem(0)

    lines =
      for {article, nth} <- Enum.zip(read_also, @read_also_after) do
        {index, _text} = Enum.at(texts, nth, {last, nil})
        {index, {:read_also, article}}
      end

    (blocks ++ lines)
    |> Enum.sort_by(fn {index, _block} -> index end)
    |> Enum.map(fn {_index, block} -> block end)
  end

  defp block(text) do
    lines = String.split(text, "\n", trim: true)

    cond do
      heading = Regex.run(~r/^#+\s+(.+)$/s, text) ->
        {:heading, heading |> List.last() |> String.trim()}

      lines != [] and Enum.all?(lines, &(&1 =~ ~r/^\s*[-*]\s+/)) ->
        {:list, :ul, Enum.map(lines, &String.replace(&1, ~r/^\s*[-*]\s+/, ""))}

      lines != [] and Enum.all?(lines, &(&1 =~ ~r/^\s*\d+[.)]\s+/)) ->
        {:list, :ol, Enum.map(lines, &String.replace(&1, ~r/^\s*\d+[.)]\s+/, ""))}

      true ->
        {:paragraph, text}
    end
  end

  # The paragraph's text with its links in it.
  defp parts(text, links) do
    {parts, from} =
      links
      |> Enum.sort_by(& &1.at)
      |> Enum.reduce({[], 0}, fn %{at: at, size: size, article: article}, {parts, from} ->
        link = {binary_part(text, at, size), article}
        {[link, binary_part(text, from, at - from) | parts], at + size}
      end)

    [binary_part(text, from, byte_size(text) - from) | parts]
    |> Enum.reverse()
    |> Enum.reject(&(&1 == ""))
  end

  ## Choosing links

  # Puts the related articles in order: the more alike and the newer, the
  # better. Being new counts in full only for one that is enough alike, so a
  # new story about something else does not take the place of a related one.
  defp rank(related) do
    dates =
      related
      |> Enum.map(& &1.article.published_at)
      |> Enum.uniq()
      |> Enum.sort({:asc, DateTime})

    # From 0 for the oldest to 1 for the newest.
    newness =
      for {date, place} <- Enum.with_index(dates, 1), into: %{}, do: {date, place / length(dates)}

    related
    |> Enum.map(fn %{article: article, score: score} = link ->
      new = newness[article.published_at] * min(score / @alike, 1)
      worth = @alike_worth * min(score, 0.3) + @newest_worth * new
      Map.put(link, :worth, worth)
    end)
    |> Enum.sort_by(&(-&1.worth))
  end

  # Takes the best phrases first, one per paragraph, then a second and a third
  # in the paragraphs that have more, until there are enough.
  defp links(texts, related, common) do
    text = read(texts, related, common)

    phrases =
      related
      |> Enum.flat_map(fn link ->
        for phrase <- phrases(text.headlines[link.article.title], link.score, text) do
          Map.merge(phrase, %{article: link.article, score: phrase.score + link.worth})
        end
      end)
      |> Enum.sort_by(&{-&1.score, &1.first})

    # Two links about the same word only when there is nothing else.
    rounds = for n <- 1..@max_per_paragraph, seeds <- [:new, :any], do: {n, seeds}

    for round <- rounds, phrase <- phrases, reduce: [] do
      chosen -> if fits?(phrase, chosen, round), do: [phrase | chosen], else: chosen
    end
  end

  defp fits?(phrase, chosen, {per_paragraph, seeds}) do
    length(chosen) < @max_inline and
      Enum.count(chosen, &(&1.paragraph == phrase.paragraph)) < per_paragraph and
      not Enum.any?(chosen, fn link ->
        link.article == phrase.article or link.words == phrase.words or
          (seeds == :new and link.seed == phrase.seed) or
          (link.first - @apart <= phrase.last and phrase.first <= link.last + @apart)
      end)
  end

  # Everything needed to compare the text with the headlines. Words are
  # compared by their `key`, which all forms of a word share.
  defp read(texts, related, common) do
    titles = related |> Enum.map(& &1.article.title) |> Enum.uniq()
    parts = MapSet.new(titles |> Enum.join("\n") |> Words.han_parts(2..6))

    words =
      for {paragraph, text} <- texts,
          word <- Words.words(text, parts),
          do: Map.put(word, :paragraph, paragraph)

    headlines = Map.new(titles, &{&1, Enum.map(Words.words(&1), fn word -> word.word end)})
    keys = Words.keys(Enum.map(words, & &1.word) ++ Enum.concat(Map.values(headlines)))

    words =
      for {word, index} <- Enum.with_index(words) do
        rank = Map.get(common.words, word.word, @common)
        Map.merge(word, %{key: keys[word.word], index: index, rank: rank})
      end

    # Chinese words are only cut out of the text, so look for those as text.
    han = for %{word: word} <- words, Words.han?(word), uniq: true, do: word

    %{
      pairs: common.pairs,
      words: List.to_tuple(words),
      places: Enum.group_by(words, & &1.key, & &1.index),
      weights: weights(words),
      headlines:
        Map.new(headlines, fn {title, words} ->
          han = for word <- han, String.contains?(title, word), do: word
          {title, MapSet.new(words ++ han, &Map.get(keys, &1, &1))}
        end)
    }
  end

  # The phrases of the text around each telling word it shares with a headline.
  defp phrases(headline, score, text) do
    # The less alike the two articles are, the more should be in common.
    needed =
      cond do
        score >= @alike -> 2
        score >= @a_little_alike -> 3
        true -> 6
      end

    least = if score >= @alike, do: 1, else: 2

    for key <- headline,
        weight = Map.get(text.weights, key, 0),
        weight > 0,
        index <- text.places[key],
        phrase = best_phrase(index, headline, text),
        phrase.shared >= least do
      first = elem(text.words, phrase.first)
      last = elem(text.words, phrase.last)

      Map.merge(phrase, %{
        paragraph: first.paragraph,
        at: first.at,
        size: last.at + last.size - first.at,
        seed: key,
        words: for(i <- phrase.first..phrase.last, do: elem(text.words, i).key),
        score: phrase.score + weight - 4 * max(needed - phrase.shared, 0)
      })
    end
  end

  # The most natural phrase around a word: one between words that only hold
  # others together, or punctuation, like "Iranian oil exports" in "sanctions
  # on Iranian oil exports and".
  defp best_phrase(index, headline, text) do
    for size <- 1..@longest_phrase,
        first <- max(index - size + 1, 0)..index,
        last = first + size - 1,
        last < tuple_size(text.words),
        phrase = for(i <- first..last, do: elem(text.words, i)),
        Enum.all?(tl(phrase), & &1.joined?),
        around = {before(first, text.words), next(last, text.words)},
        whole?(phrase, around, text) do
      shared =
        phrase
        |> Enum.uniq_by(& &1.key)
        |> Enum.filter(&(&1.key in headline))
        |> Enum.map(&Map.get(text.weights, &1.key, 0))

      %{
        first: first,
        last: last,
        shared: Enum.sum(shared),
        score: score(phrase, around) + 2 * Enum.count(shared, &(&1 > 0))
      }
    end
    |> Enum.max_by(& &1.score, fn -> %{shared: 0} end)
  end

  # The word before and the one after, unless punctuation comes first.
  defp before(index, words) do
    if index > 0 and elem(words, index).joined?, do: elem(words, index - 1)
  end

  defp next(index, words) do
    if index + 1 < tuple_size(words) do
      next = elem(words, index + 1)
      if next.joined?, do: next
    end
  end

  # Starts and ends well, and takes no half of a pair like "Supreme Court".
  defp whole?(phrase, {before, next}, text) do
    starts_well?(phrase, text) and ends_well?(phrase, text) and
      not together?(before, hd(phrase), text) and not together?(List.last(phrase), next, text)
  end

  # A phrase does not start or end with a word that only holds others together,
  # unless that is part of a pair like "New York".
  defp starts_well?([word | rest], text),
    do: edge?(word) or (rest != [] and together?(word, hd(rest), text))

  defp ends_well?(phrase, text) do
    [word | rest] = Enum.reverse(phrase)
    edge?(word) or (rest != [] and together?(hd(rest), word, text))
  end

  defp edge?(word), do: not filler?(word) and not (word.word =~ ~r/^\p{N}/u)

  defp boundary?(word), do: is_nil(word) or filler?(word)

  defp together?(nil, _word, _text), do: false
  defp together?(_word, nil, _text), do: false

  defp together?(one, other, text),
    do: Words.pair(one.word, other.word) in text.pairs

  defp filler?(word) do
    word.rank < @filler or Words.filler?(word.word)
  end

  defp score(phrase, {before, next}) do
    Enum.sum([
      size_score(phrase),
      if(boundary?(before), do: 2, else: 0),
      if(boundary?(next), do: 2, else: 0),
      # Not half of a name.
      if(before && before.capital? && hd(phrase).capital?, do: -5, else: 0),
      if(next && next.capital? && List.last(phrase).capital?, do: -5, else: 0),
      # Better to start and end with a word that says something.
      if(hd(phrase).rank < @common and not hd(phrase).name?, do: -3, else: 0),
      if(List.last(phrase).rank < @common and not List.last(phrase).name?, do: -3, else: 0),
      # An English phrase that stops at its verb or adverb, like "banks agreed".
      if(List.last(phrase).word =~ ~r/^[a-z]{3,}(ed|ly)$/, do: -3, else: 0),
      # "Rutte said NATO" joins the halves of two thoughts. "NATO is a defensive
      # alliance" is one.
      if(Enum.any?(phrase, &(&1.word in @reporting)), do: -6, else: 0),
      -2 * Enum.count(phrase, &filler?/1),
      if(defines?(phrase), do: 2, else: 0)
    ])
  end

  # Says what something is, in English.
  defp defines?(phrase) do
    phrase
    |> Enum.map(& &1.word)
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.any?(&(&1 in [["is", "a"], ["is", "an"]]))
  end

  # Three to five words, or as much in a language without spaces.
  defp size_score(phrase) do
    size =
      if Enum.any?(phrase, &Words.spaceless?(&1.word)),
        do: phrase |> Enum.map(&Words.letters(&1.word)) |> Enum.sum() |> div(2) |> min(6),
        else: length(phrase)

    cond do
      size in 3..5 -> 6
      size == 2 -> 2
      true -> 0
    end
  end

  # How much each word says about the text: 3 for a name, 2 for a word it
  # repeats, 1 for any other that few articles use, and 0 for the rest.
  defp weights(words) do
    words
    |> Enum.group_by(& &1.key)
    |> Map.new(fn {key, uses} ->
      word = hd(uses).word
      rank = uses |> Enum.map(& &1.rank) |> Enum.min()
      missing = least_letters(word) - Words.letters(word)

      weight =
        cond do
          word =~ ~r/^\p{N}/u or rank < @common_name or Words.filler?(word) -> 0
          Enum.any?(uses, & &1.name?) -> 3
          rank < @common or missing > 2 -> 0
          length(uses) > 1 and missing <= 0 -> 2
          true -> 1
        end

      {key, weight}
    end)
  end

  # How long a word must be to say something alone. Two shorter ones can.
  defp least_letters(word) do
    cond do
      word =~ ~r/^[\x{3041}-\x{309F}]/u -> 99
      Words.han?(word) or word =~ ~r/^\p{Hangul}/u -> 2
      word =~ ~r/^[\p{Katakana}\p{Hebrew}\p{Arabic}]/u -> 4
      # Vietnamese puts a space between syllables.
      word =~ ~r/[ăđơưạảấầẩẫậắằẳẵặẹẻẽếềểễệỉịọỏốồổỗộớờởỡợụủứừửữựỳỵỷỹ]/u -> 4
      true -> 5
    end
  end
end
