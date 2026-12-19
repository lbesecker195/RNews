defmodule RNews.News.Credits do
  @moduledoc """
  Finds where an article says which news outlet its story came from, such as
  "as first reported by CNBC" or "told Reuters". The articles of our sites do
  not say that; the foot of each page says that they are written from published
  reporting.
  """

  @phrases [
    ~r/\b(?:first|originally|initially|previously) (?:reported|published) (?:by|in|on)\b[^.,;]*/iu,
    ~r/\bas reported (?:by|in|on)\b[^.,;]*/iu,
    ~r/\baccording to (?:original |the original )?reporting (?:by|from|in)\b[^.,;]*/iu,
    ~r/\b(?:according to|as of) the article\b|\bthe article (?:says|said|notes|lists|describes|also)\b/iu
  ]

  @doc "Whether the title, summary or body of `article` credits an outlet."
  def any?(article, publisher), do: find(article, publisher) != []

  @doc """
  The phrases that credit an outlet. `publisher` is the one that the story was
  read from; others are only found in phrases that can mean nothing else.
  """
  def find(article, publisher) do
    text = Enum.join([article.title, article.summary, article.body], "\n")

    (@phrases ++ about(publisher))
    |> Enum.flat_map(&Regex.scan(&1, text, capture: :first))
    |> List.flatten()
    |> Enum.map(&String.trim/1)
    |> Enum.uniq()
  end

  defp about(publisher) do
    case names(publisher) do
      [] ->
        []

      names ->
        name = "(?:the )?(?:#{Enum.map_join(names, "|", &Regex.escape/1)})(?!\\w)"
        [Regex.compile!("\\b(?:told|reporting by|reported by|interview with) #{name}", "iu")]
    end
  end

  # Google News has names such as "NASA (.gov)" and "nature.com".
  defp names(publisher) do
    short =
      (publisher || "")
      |> String.replace(~r/\s*\(.*?\)/, "")
      |> String.replace(~r/^the /i, "")
      |> String.trim()

    [short, String.replace(short, ~r/\.[a-z.]{2,6}$/i, "")]
    |> Enum.filter(&(String.length(&1) > 2))
    |> Enum.uniq()
  end
end
