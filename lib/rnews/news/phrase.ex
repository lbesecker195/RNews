defmodule RNews.News.Phrase do
  @moduledoc """
  Search phrases written by Claude, such as "Best Bitcoin Predictions of
  {year}", which links use as their text. `{year}` is the current year.
  """

  @doc "A phrase ready to save, or nil if it cannot be used."
  def clean(phrase) when is_binary(phrase) do
    phrase =
      phrase
      |> String.trim()
      |> String.replace(~r/^\d+[.)]\s*/, "")
      |> String.replace(~r/(?<!\d)20\d\d(?!\d)/, "{year}")

    rest = String.replace(phrase, "{year}", "")

    if String.trim(rest) != "" and not String.contains?(rest, ["{", "}"]) and
         String.length(phrase) <= 80,
       do: phrase
  end

  def clean(_), do: nil

  @doc "The phrase as it is shown."
  def show(phrase),
    do: String.replace(phrase, "{year}", Integer.to_string(Date.utc_today().year))
end
