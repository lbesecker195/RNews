defmodule RNewsWeb.Site.Interlinks do
  @moduledoc """
  Places links to related articles in an article's text.

  A link goes on a phrase of the text that is also in the related article's
  headline, such as a company's name. It works on any language's text, because
  it compares the translated text with the translated headline. A related
  article that shares no good phrase, or is only a little like this one, gets
  a "Read also" line instead.

  A paragraph that starts with `## ` is a heading, and one whose lines all
  start with `- ` or `1. ` is a list. Neither gets links. Articles brought
  over from the older RNews1 have them (see `RNews.News.ArchiveImport`).
  """

  @max_inline 10
  @max_read_also 2
  @read_also_after [2, 5]
  @longest_phrase 6

  @doc """
  Splits an article into blocks to show in order:

    * `{:paragraph, parts}`, where each part is text or a `{text, article}` link
    * `{:heading, text}`
    * `{:list, :ul | :ol, items}`
    * `{:read_also, article}`, after the third and the sixth paragraph

  `links` are the related articles, best first, as `{article, terms}`.
  """
  def max_inline, do: @max_inline

  def blocks(paragraphs, links) do
    phrases = Enum.map(links, fn {article, _terms} -> phrases(article.title) end)
    uses = phrases |> Enum.flat_map(& &1) |> Enum.frequencies()

    {paragraphs, rest} =
      links
      |> Enum.zip(phrases)
      |> Enum.reduce({Enum.map(paragraphs, &block/1), []}, fn {{article, terms}, phrases}, acc ->
        {paragraphs, rest} = acc
        free = MapSet.difference(phrases, linked_phrases(paragraphs))
        anchor? = &good_anchor?(&1, &2, terms, uses)

        case terms != [] and place(paragraphs, article, free, anchor?) do
          false -> {paragraphs, [article | rest]}
          nil -> {paragraphs, [article | rest]}
          paragraphs -> {paragraphs, rest}
        end
      end)

    read_also = rest |> Enum.reverse() |> Enum.take(@max_read_also)
    texts = for {parts, index} <- Enum.with_index(paragraphs), is_list(parts), do: index

    paragraphs
    |> Enum.with_index(fn
      parts, index when is_list(parts) -> {index, {:paragraph, parts}}
      block, index -> {index, block}
    end)
    |> Enum.concat(
      for {article, nth} <- Enum.zip(read_also, @read_also_after),
          do:
            {Enum.at(texts, nth) || List.last(texts, length(paragraphs) - 1),
             {:read_also, article}}
    )
    |> Enum.sort_by(fn {index, _block} -> index end)
    |> Enum.map(fn {_index, block} -> block end)
  end

  # A paragraph is a list of parts, the text alone until it gets a link.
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
        [text]
    end
  end

  defp linked_phrases(paragraphs) do
    for parts when is_list(parts) <- paragraphs, {text, _article} <- parts, into: MapSet.new() do
      text |> words() |> phrase()
    end
  end

  # Links the best phrase in the paragraphs that have no link yet, or nil.
  defp place(paragraphs, article, phrases, anchor?) do
    placed = Enum.count(paragraphs, &match?([_, _ | _], &1))

    best =
      for {[text], index} <- Enum.with_index(paragraphs),
          placed < @max_inline,
          {at, size} <- matches(text, phrases, anchor?),
          do: {index, text, at, size}

    case Enum.max_by(best, fn {_index, _text, _at, size} -> size end, fn -> nil end) do
      nil ->
        nil

      {index, text, at, size} ->
        <<before::binary-size(^at), phrase::binary-size(^size), rest::binary>> = text
        List.replace_at(paragraphs, index, [before, {phrase, article}, rest])
    end
  end

  # Where the text has one of `phrases`, as `{position, size}` in bytes.
  defp matches(text, phrases, anchor?) do
    words = words(text)

    for length <- 1..@longest_phrase,
        window <- Enum.chunk_every(words, length, 1, :discard),
        MapSet.member?(phrases, phrase(window)),
        unbroken?(window, text),
        anchor?.(window, text) do
      {_, at, _} = hd(window)
      {_, last_at, last_size} = List.last(window)
      {at, last_at + last_size - at}
    end
  end

  # Every run of one to six words in a headline.
  defp phrases(title) do
    words = words(title)

    for length <- 1..@longest_phrase,
        window <- Enum.chunk_every(words, length, 1, :discard),
        into: MapSet.new(),
        do: phrase(window)
  end

  defp phrase(window), do: Enum.map_join(window, " ", fn {word, _at, _size} -> word end)

  # `{lowercase word, position, size}`. Japanese and Chinese put no spaces
  # between words, so there a word is a run of one kind of character.
  defp words(text) do
    for [{at, size}] <-
          Regex.scan(
            ~r/[\p{Latin}\p{M}\p{N}]+(?:['’&.\-][\p{Latin}\p{M}\p{N}]+)*|\p{Han}+|[\p{Katakana}ー]+|\p{Hiragana}+|[\p{L}\p{M}\p{N}\x{200C}]+/u,
            text,
            return: :index
          ),
        do: {text |> binary_part(at, size) |> String.downcase(), at, size}
  end

  # No punctuation between the words.
  defp unbroken?(window, text) do
    window
    |> Enum.zip(tl(window))
    |> Enum.all?(fn {{_, at, size}, {_, next, _}} ->
      binary_part(text, at + size, next - at - size) in ["", " ", "-", " "]
    end)
  end

  # A rare word the two articles share, or two long words that only one of the
  # related headlines has.
  defp good_anchor?(window, text, terms, uses) do
    words = for {word, _at, _size} <- window, do: word

    edge?(hd(window), text) and edge?(List.last(window), text) and
      ((Enum.any?(words, &term?(&1, terms)) and not short_word?(window, text)) or
         (uses[phrase(window)] == 1 and
            (Enum.count(words, &(String.length(&1) >= 5)) >= 2 or
               Enum.any?(words, &(&1 =~ ~r/^[\p{Katakana}ー]{4,}$/u)))))
  end

  defp term?(word, terms) do
    word |> String.split(~r/[^\p{L}\p{N}]+/u, trim: true) |> Enum.any?(&(&1 in terms))
  end

  # One word under five letters, such as "Mark" or "deal", says too little.
  defp short_word?([{word, at, size}], text) do
    String.length(word) < 5 and
      not (binary_part(text, at, size) =~ ~r/^(\p{Lu}[\p{Lu}\p{N}]+|.*\p{Ll}\p{Lu}.*)$/u)
  end

  defp short_word?(_window, _text), do: false

  # A phrase starts and ends with a longer word or initials, not "of" or "The".
  defp edge?({word, at, size}, text) do
    String.length(word) >= 4 or binary_part(text, at, size) =~ ~r/^\p{Lu}[\p{Lu}\p{N}]+$/u
  end
end
