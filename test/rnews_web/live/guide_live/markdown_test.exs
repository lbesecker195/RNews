defmodule RNewsWeb.GuideLive.MarkdownTest do
  use ExUnit.Case, async: true

  alias RNewsWeb.GuideLive.Markdown

  defp text(text, marks \\ []), do: %{"type" => "text", "text" => text, "marks" => marks}
  defp p(content), do: %{"type" => "paragraph", "content" => content}
  defp doc(blocks), do: %{"type" => "doc", "content" => blocks}
  defp mark(type, attrs \\ nil), do: %{"type" => type, "attrs" => attrs}

  test "gives the editor HTML for each block" do
    markdown = """
    Text with **bold**, *italics*, `code` and [a link](https://example.com/a).

    ### A heading

    - One
    - Two

    1. First

    | A | B \\| C |
    |---|---|
    | 1 | 2 |

    \\# Not a heading <b>
    """

    assert Markdown.to_html(markdown) ==
             "<p>Text with <strong>bold</strong>, <em>italics</em>, <code>code</code> and " <>
               ~s(<a href="https://example.com/a">a link</a>.</p>) <>
               "<h2>A heading</h2><ul><li><p>One</p></li><li><p>Two</p></li></ul>" <>
               "<ol><li><p>First</p></li></ol>" <>
               "<table><tbody><tr><th><p>A</p></th><th><p>B | C</p></th></tr>" <>
               "<tr><td><p>1</p></td><td><p>2</p></td></tr></tbody></table>" <>
               "<p># Not a heading &lt;b&gt;</p>"
  end

  test "turns the editor's document into the Markdown pages show" do
    link = mark("link", %{"href" => "https://example.com/"})

    document =
      doc([
        p([
          text("Use "),
          text("bold ", [mark("bold")]),
          text("and "),
          text("a link", [link]),
          text(".")
        ]),
        p([
          text("Not "),
          text("this", [mark("link", %{"href" => "javascript:x"})]),
          text(", 3*4 or [x].")
        ]),
        p([text("both", [mark("bold"), mark("italic")]), text(" "), text("x`y", [mark("code")])]),
        p([text("# hash")]),
        p([text("2. number")]),
        p([]),
        %{"type" => "heading", "attrs" => %{"level" => 2}, "content" => [text("Title")]},
        %{
          "type" => "bulletList",
          "content" => [
            %{
              "type" => "listItem",
              "content" => [
                p([text("a")]),
                %{
                  "type" => "orderedList",
                  "content" => [%{"type" => "listItem", "content" => [p([text("nested")])]}]
                }
              ]
            }
          ]
        },
        %{
          "type" => "table",
          "content" => [
            %{
              "type" => "tableRow",
              "content" => [
                %{"type" => "tableHeader", "content" => [p([text("A|B")])]},
                %{"type" => "tableHeader", "content" => [p([text("C")])]}
              ]
            },
            %{
              "type" => "tableRow",
              "content" => [%{"type" => "tableCell", "content" => [p([text("1")])]}]
            },
            %{"type" => "tableRow", "content" => [%{"type" => "tableCell", "content" => [p([])]}]}
          ]
        }
      ])

    assert Markdown.from_editor(document) ==
             """
             Use **bold** and [a link](https://example.com/).

             Not this, 3\\*4 or \\[x\\].

             **both** `xy`

             \\# hash

             2\\. number

             ## Title

             - a
             - nested

             | A\\|B | C |
             |---|---|
             | 1 |  |\
             """
  end

  test "the Markdown reads back as the same text" do
    document =
      doc([
        p([text("A * star, a "), text("code", [mark("code")]), text(" and a \\ backslash.")]),
        p([text("- not a list")])
      ])

    markdown = Markdown.from_editor(document)

    assert Markdown.to_html(markdown) ==
             "<p>A * star, a <code>code</code> and a \\ backslash.</p><p>- not a list</p>"
  end

  test "an empty or unreadable document has no text" do
    assert Markdown.from_editor(doc([p([])])) == ""
    assert Markdown.from_editor("not json") == ""
    assert Markdown.from_editor(nil) == ""
  end
end
