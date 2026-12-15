defmodule RNews.News.GuideFileTest do
  use ExUnit.Case, async: true

  alias RNews.News.GuideFile

  test "reads the front matter and the text, without the heading that repeats the title" do
    text = """
    ---
    tag: Google Analytics Alternatives
    title: "Best \\"GA4\\" Alternatives in 2026"
    meta_description: "What to use instead: free and paid."
    target_keywords:
      - best Google Analytics alternatives
      - GA4 alternative
    ---

    # Best "GA4" Alternatives in 2026

    First paragraph.

    ## A heading

    | A | B |
    |---|---|
    | 1 | 2 |
    """

    assert {:ok, guide} = GuideFile.parse(text)
    assert guide.name == "Google Analytics Alternatives"
    assert guide.title == ~s(Best "GA4" Alternatives in 2026)
    assert guide.summary == "What to use instead: free and paid."
    assert guide.keywords == ["best Google Analytics alternatives", "GA4 alternative"]
    assert guide.body == "First paragraph.\n\n## A heading\n\n| A | B |\n|---|---|\n| 1 | 2 |"
  end

  test "reads plain Markdown, with its heading as the title" do
    assert GuideFile.read("# The Title\n\nText.") ==
             %{name: nil, title: "The Title", summary: nil, keywords: [], body: "Text."}

    assert {:error, _} = GuideFile.parse("# The Title\n\nText.")
  end

  test "says what is missing" do
    assert {:error, message} = GuideFile.parse("---\ntitle: T\n---\nText")
    assert message =~ "tag, title, meta_description and target_keywords"
    assert {:error, _} = GuideFile.parse("No front matter")
  end
end
