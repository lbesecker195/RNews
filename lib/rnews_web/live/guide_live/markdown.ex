defmodule RNewsWeb.GuideLive.Markdown do
  @moduledoc """
  Moves a guide's text between the Markdown it is kept in and the guide
  editor (`assets/js/guide_editor.js`, Tiptap). `to_html/1` gives the editor
  its HTML, and `from_editor/1` turns the editor's document (ProseMirror JSON)
  back into Markdown.

  Only what news pages show is kept: paragraphs, `## ` headings, lists, tables,
  and **bold**, *italics*, `code` and links to http(s) addresses within them.
  A nested list is flattened, and a line break becomes a space.
  """

  alias RNews.News.Article
  alias RNewsWeb.Site.{Interlinks, PageHTML}

  @doc "The Markdown text as HTML for the editor."
  def to_html(markdown) when is_binary(markdown) do
    %{body: markdown}
    |> Article.paragraphs()
    |> Enum.map(&(&1 |> Interlinks.block() |> block_html()))
    |> IO.iodata_to_binary()
  end

  def to_html(nil), do: ""

  defp block_html({:heading, text}), do: ["<h2>", inline_html(text), "</h2>"]
  defp block_html({:paragraph, text}), do: ["<p>", inline_html(text), "</p>"]
  defp block_html({:table, []}), do: []

  defp block_html({:list, kind, items}) do
    ["<#{kind}>", Enum.map(items, &["<li><p>", inline_html(&1), "</p></li>"]), "</#{kind}>"]
  end

  defp block_html({:table, [header | rows]}) do
    row = fn cells, tag ->
      ["<tr>", Enum.map(cells, &["<#{tag}><p>", inline_html(&1), "</p></#{tag}>"]), "</tr>"]
    end

    ["<table><tbody>", row.(header, "th"), Enum.map(rows, &row.(&1, "td")), "</tbody></table>"]
  end

  defp inline_html(text) do
    Enum.map(PageHTML.inline_pieces(text), fn
      {:bold, text} -> ["<strong>", escape_html(text), "</strong>"]
      {:em, text} -> ["<em>", escape_html(text), "</em>"]
      {:code, text} -> ["<code>", escape_html(text), "</code>"]
      {:link, text, url} -> [~s(<a href="), escape_html(url), ~s(">), escape_html(text), "</a>"]
      text -> escape_html(text)
    end)
  end

  defp escape_html(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  @doc "The editor's document as Markdown, or `\"\"` when it has no text."
  def from_editor(%{"type" => "doc"} = doc) do
    doc |> content() |> Enum.map(&block/1) |> Enum.reject(&(&1 == "")) |> Enum.join("\n\n")
  end

  def from_editor(json) when is_binary(json) do
    case Jason.decode(json) do
      {:ok, doc} -> from_editor(doc)
      {:error, _} -> ""
    end
  end

  def from_editor(_), do: ""

  defp block(%{"type" => "heading"} = node) do
    case text(node) do
      "" -> ""
      text -> "## " <> text
    end
  end

  defp block(%{"type" => type} = node) when type in ["bulletList", "orderedList"] do
    node
    |> list_items()
    |> Enum.reject(&(&1 == ""))
    |> Enum.with_index(1)
    |> Enum.map_join("\n", fn {text, n} ->
      if type == "bulletList", do: "- " <> text, else: "#{n}. " <> text
    end)
  end

  defp block(%{"type" => "table"} = node) do
    rows =
      for row <- content(node),
          cells = Enum.map(content(row), &cell/1),
          Enum.any?(cells, &(&1 != "")),
          do: cells

    case rows do
      [] ->
        ""

      [header | rows] ->
        width = length(header)
        line = fn cells -> "| " <> Enum.join(cells, " | ") <> " |" end
        pad = fn cells -> Enum.take(cells ++ List.duplicate("", width), width) end

        Enum.join(
          [
            line.(header),
            "|" <> String.duplicate("---|", width) | Enum.map(rows, &line.(pad.(&1)))
          ],
          "\n"
        )
    end
  end

  # A paragraph, or anything else with text in it.
  defp block(node), do: node |> text() |> escape_start()

  # Items of nested lists follow their parent's.
  defp list_items(list) do
    Enum.flat_map(content(list), fn item ->
      {lists, blocks} =
        Enum.split_with(content(item), &(&1["type"] in ["bulletList", "orderedList"]))

      [join_texts(blocks) | Enum.flat_map(lists, &list_items/1)]
    end)
  end

  defp cell(node), do: node |> content() |> join_texts() |> String.replace("|", "\\|")

  defp join_texts(blocks) do
    blocks |> Enum.map(&text/1) |> Enum.reject(&(&1 == "")) |> Enum.join(" ")
  end

  defp text(node) do
    node
    |> content()
    |> Enum.map(fn
      %{"type" => "text"} = text -> marked(text)
      %{"type" => "hardBreak"} -> " "
      %{"content" => _} = inner -> [" ", text(inner), " "]
      _ -> ""
    end)
    |> IO.iodata_to_binary()
    |> String.replace(~r/\s+/u, " ")
    |> String.trim()
  end

  # Text with its marks, which keep their spaces outside: "*word* ", not "*word *".
  defp marked(%{"text" => text} = node) do
    marks = Map.new(node["marks"] || [], &{&1["type"], &1["attrs"] || %{}})
    [_, lead, core, trail] = Regex.run(~r/^(\s*)(.*?)(\s*)$/su, text)
    href = get_in(marks, ["link", "href"])

    core =
      cond do
        core == "" ->
          ""

        is_binary(href) and href =~ ~r{^https?://[^\s)]+$} ->
          "[" <> String.replace(core, ["[", "]"], "") <> "](" <> href <> ")"

        Map.has_key?(marks, "code") ->
          "`" <> String.replace(core, "`", "") <> "`"

        Map.has_key?(marks, "bold") ->
          "**" <> (core |> String.replace("*", "") |> escape()) <> "**"

        Map.has_key?(marks, "italic") ->
          "*" <> (core |> String.replace("*", "") |> escape()) <> "*"

        true ->
          escape(core)
      end

    lead <> core <> trail
  end

  defp escape(text), do: String.replace(text, ~r/[\\`*\[\]]/, "\\\\\\0")

  # A paragraph that would start a heading, list or table otherwise.
  defp escape_start(text) do
    cond do
      text =~ ~r/^(#|\||[-+]\s)/ -> "\\" <> text
      text =~ ~r/^\d+[.)]\s/ -> String.replace(text, ~r/^(\d+)([.)])/, "\\1\\\\\\2")
      true -> text
    end
  end

  defp content(node), do: node["content"] || []
end
