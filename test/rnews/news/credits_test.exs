defmodule RNews.News.CreditsTest do
  use ExUnit.Case, async: true

  alias RNews.News.Credits

  defp find(text, publisher \\ "CNBC"),
    do: Credits.find(%{title: "T", summary: "S", body: text}, publisher)

  test "finds where a text credits an outlet" do
    for text <- [
          "Prices fell, as first reported by CNBC.",
          "As reported by Reuters, prices fell.",
          "The account, originally published in Time, is long.",
          "Prices fell, according to reporting by Politico.",
          "Prices fell, according to the article.",
          "The article says prices fell.",
          "He told CNBC that prices fell.",
          "Prices fell, she said in an interview with CNBC."
        ],
        do: assert([_ | _] = find(text), text)

    assert [_] = find("Officials told the Guardian so.", "The Guardian")
    assert [_] = find("He told Nature so.", "nature.com")
    assert [_] = find("The work, reported by NASA, is new.", "NASA (.gov)")
    assert Credits.any?(%{title: "T", summary: "As first reported by CNBC", body: "B"}, nil)
  end

  test "leaves other attributions" do
    for text <- [
          "CNBC will lay off 40 people, the company said.",
          "Prices fell, according to the Labor Department.",
          "He told reporters that prices reportedly fell.",
          "She told CNBCx so."
        ],
        do: assert(find(text) == [], text)

    assert find("NASA said the launch is on Friday, according to NASA.", "NASA (.gov)") == []
  end
end
