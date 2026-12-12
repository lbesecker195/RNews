defmodule RNews.News.TagNames do
  @moduledoc """
  What texts call a tag: its name, and the short form that its search phrases
  use instead, such as "Fed" for "Federal Reserve". Works in any language.
  """

  alias RNews.News.Words

  # A short form is in most of the phrases without the name, of which there
  # must be a few.
  @at_least 8
  @share 0.6

  @doc "The tag's names in the language of `name` and `phrases`."
  def list(name, phrases) do
    # "Food and Drug Administration (FDA)"
    name = String.replace(name, ~r/\s*[(（][^)）]*[)）]/u, "")
    phrases = Enum.map(phrases, &words/1)
    name_words = words(name)
    keys = Words.keys(Enum.concat([name_words | phrases]))
    key = fn words -> Enum.map(words, &keys[&1]) end
    name_keys = key.(name_words)

    without = Enum.reject(phrases, &within?(name_keys, key.(&1)))

    {short, count} =
      without
      |> Enum.flat_map(
        &(&1
          |> Enum.reject(fn word -> Words.filler?(word) end)
          |> Enum.uniq_by(fn word -> keys[word] end))
      )
      |> Enum.group_by(&keys[&1])
      |> Enum.map(fn {_key, uses} -> {most_used(uses), length(uses)} end)
      |> Enum.max_by(&elem(&1, 1), fn -> {nil, 0} end)

    if count >= @at_least and count >= @share * length(without),
      do: [name, short],
      else: [name]
  end

  defp words(text), do: for(%{word: word} <- Words.words(text), do: word)

  defp most_used(words), do: words |> Enum.frequencies() |> Enum.max_by(&elem(&1, 1)) |> elem(0)

  @doc "Is the one list in the other, in a row?"
  def within?([], _list), do: false

  def within?(part, list),
    do: list |> Enum.chunk_every(length(part), 1, :discard) |> Enum.any?(&(&1 == part))
end
