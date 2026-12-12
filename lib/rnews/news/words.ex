defmodule RNews.News.Words do
  @moduledoc """
  Splits text into words in any language, for `RNews.News.CommonWords` and
  `RNewsWeb.Site.Interlinks`.

  Chinese characters and kana are matched by their range, because `\\p{Han}`
  also matches the punctuation that goes with them.
  """

  # Chinese characters that hold a sentence together, or end a word.
  @chinese_filler ~w(的 了 在 是 和 与 及 或 对 将 为 被 把 从 到 由 于 以 其 该 这 那 等 也 都 并 已 就 而 但 不 有 个 称 说 年 月 日)

  @doc "Is this a word of Chinese characters, which Japanese has too?"
  def han?(word), do: word =~ ~r/^[\x{3400}-\x{9FFF}々]/u

  @doc "Is this a word of a language that puts no spaces between words?"
  def spaceless?(word), do: word =~ ~r/^[\x{3041}-\x{30FF}\x{3400}-\x{9FFF}々]/u

  @doc "Does this word only hold others together, whatever the text is about?"
  def filler?(word), do: word in @chinese_filler or word =~ ~r/^[\x{3041}-\x{309F}]/u

  def letters(word), do: word |> String.to_charlist() |> length()

  @doc """
  The words of a text in order, each a map with:

    * `:word`, in lowercase
    * `:at` and `:size`, where it is in the text, in bytes
    * `:joined?`, whether it can be in one phrase with the word before it
    * `:capital?`, and `:name?` for a capital that is not just there because a
      sentence starts

  Japanese and Chinese put no spaces between words. There a word is a run of
  one kind of character, and one of Chinese characters is cut into those of
  `parts` that it has.
  """
  def words(text, parts \\ nil) do
    fillers = if text =~ ~r/[\x{3041}-\x{309F}]/u, do: [], else: @chinese_filler

    ~r/[\p{Latin}\p{M}\p{N}]+(?:['’&.\-][\p{Latin}\p{M}\p{N}]+)*|[\x{3400}-\x{9FFF}々]+|[\x{30A1}-\x{30FA}ー]+|[\x{3041}-\x{309F}]+|[^\P{L}\x{3041}-\x{30FF}\x{3400}-\x{9FFF}][\p{L}\p{M}\p{N}\x{200C}]*/u
    |> Regex.scan(text, return: :index)
    |> Enum.flat_map(fn [{at, size} = place] ->
      word = binary_part(text, at, size)
      if parts && han?(word), do: word |> cut(parts, fillers) |> places(at), else: [place]
    end)
    |> Enum.map_reduce(0, fn {at, size}, from ->
      {word(binary_part(text, at, size), at, binary_part(text, from, at - from)), at + size}
    end)
    |> elem(0)
  end

  # `between` is what separates it from the word before it.
  defp word(shown, at, between) do
    capital? = shown =~ ~r/^\p{Lu}/u

    %{
      word: shown |> String.downcase() |> String.replace(~r/['’]s$/u, ""),
      at: at,
      size: byte_size(shown),
      # Part of one phrase with the word before it. In Japanese only a few
      # short words connect two others.
      joined?:
        at > 0 and between in ["", " ", "-", " "] and
          not (shown =~ ~r/^[\x{3041}-\x{309F}]/u and shown not in ~w(の と や)),
      capital?: capital?,
      # Initials, or a capital inside a sentence.
      name?:
        shown =~ ~r/^\p{Lu}[\p{Lu}\p{N}]+/u or shown =~ ~r/\p{Ll}\p{Lu}/u or
          (capital? and at > 0 and letters(shown) >= 4 and not (between =~ ~r/[.!?:;"“”«»„]/u)) or
          shown =~ ~r/^[\x{30A1}-\x{30FA}ー]{4}/u
    }
  end

  @doc """
  Every two words in a row, as one string. Of Chinese characters, every two
  characters.
  """
  def pairs(text) do
    words = words(text)

    spaced =
      for {one, other} <- Enum.zip(words, Enum.drop(words, 1)),
          other.joined?,
          pair = pair(one.word, other.word),
          not han?(pair),
          do: pair

    spaced ++ han_parts(text, 2..2)
  end

  @doc "How `pairs/1` writes these two words, the second after the first."
  def pair(one, other) do
    if han?(one) and han?(other),
      do: String.last(one) <> String.first(other),
      else: one <> " " <> other
  end

  @doc "Every few Chinese characters in a row, for each of `sizes`."
  def han_parts(text, sizes) do
    for [run] <- Regex.scan(~r/[\x{3400}-\x{9FFF}々]{2,}/u, text),
        run = String.graphemes(run),
        size <- sizes,
        part <- Enum.chunk_every(run, size, 1, :discard),
        do: Enum.join(part)
  end

  # Cuts a run of Chinese characters into the longest parts that are also in a
  # headline, the characters that hold a sentence together, and what is left.
  defp cut(run, parts, fillers),
    do: run |> String.graphemes() |> cut(parts, fillers, [], []) |> Enum.reject(&(&1 == ""))

  defp cut([], _parts, _fillers, left, done),
    do: Enum.reverse([left |> Enum.reverse() |> Enum.join() | done])

  defp cut([char | rest] = chars, parts, fillers, left, done) do
    size =
      Enum.find(6..2//-1, fn size ->
        part = Enum.take(chars, size)

        length(part) == size and Enum.join(part) in parts and
          not Enum.any?(part, &(&1 in fillers))
      end)

    before = left |> Enum.reverse() |> Enum.join()

    cond do
      size ->
        {part, rest} = Enum.split(chars, size)
        cut(rest, parts, fillers, [], [Enum.join(part), before | done])

      char in fillers ->
        cut(rest, parts, fillers, [], [char, before | done])

      true ->
        cut(rest, parts, fillers, [char | left], done)
    end
  end

  defp places(words, at) do
    words
    |> Enum.map_reduce(at, fn word, at -> {{at, byte_size(word)}, at + byte_size(word)} end)
    |> elem(0)
  end

  @doc """
  Maps every word to one that stands for all its forms, such as "Россия" for
  "России": words that only differ in their last letters.
  """
  def keys(words) do
    words
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.group_by(&String.slice(&1, 0, 2))
    |> Enum.flat_map(fn {_start, words} ->
      words
      |> Enum.map_reduce([], fn word, forms ->
        case Enum.find(forms, &same_word?(&1, word)) do
          nil -> {{word, word}, [word | forms]}
          form -> {{word, form}, forms}
        end
      end)
      |> elem(0)
    end)
    |> Map.new()
  end

  defp same_word?(one, other) do
    {one, other} = {String.to_charlist(one), String.to_charlist(other)}
    longest = max(length(one), length(other))
    same = one |> Enum.zip(other) |> Enum.take_while(fn {a, b} -> a == b end) |> length()

    same >= longest - ending(hd(one), longest)
  end

  # How many of a word's last letters can differ.
  defp ending(letter, length) do
    cond do
      # Chinese and Japanese.
      letter in 0x3041..0x9FFF -> 0
      length >= 9 -> 3
      length == 8 -> 2
      # Cyrillic, Greek and others have longer endings than Latin letters.
      letter > 0x36F and length >= 6 -> 2
      length >= 5 -> 1
      # Korean puts particles after a name.
      letter in 0xAC00..0xD7A3 and length >= 3 -> 1
      true -> 0
    end
  end
end
