defmodule RNews.News.GuideFile do
  @moduledoc """
  Reads a guide written by hand from a Markdown file, for `RNews.News.Tags.pin/2`.
  The file starts with front matter:

      ---
      tag: Google Analytics Alternatives
      title: "Best Google Analytics Alternatives"
      meta_description: "What to use instead of GA4, and why."
      target_keywords:
        - best Google Analytics alternatives
        - GA4 alternative
      ---

      # Best Google Analytics Alternatives

      The text, in Markdown...

  `tag` names the tag whose page shows the guide, the first keyword gives the
  page its address, and the heading that repeats the title is left out.
  """

  @doc "The guide in the file's text, or an error that says what is missing."
  def parse(text) do
    with [_, front, body] <- String.split(text, ~r/^---\s*$/m, parts: 3),
         fields = front_matter(front),
         %{"tag" => name, "title" => title, "meta_description" => summary} <- fields,
         [_ | _] = keywords <- Map.get(fields, "target_keywords") do
      {:ok,
       %{
         name: name,
         keywords: keywords,
         title: title,
         summary: summary,
         body: body |> String.trim() |> String.replace(~r/\A#\s[^\n]*\n+/, "")
       }}
    else
      _ -> {:error, "needs front matter with tag, title, meta_description and target_keywords"}
    end
  end

  # "key: value" lines, and "  - item" lines for a list under "key:".
  defp front_matter(text) do
    text
    |> String.split("\n", trim: true)
    |> Enum.reduce({%{}, nil}, fn line, {fields, list} ->
      cond do
        item = Regex.run(~r/^\s+-\s+(.+)$/, line, capture: :all_but_first) ->
          {Map.update(
             fields,
             list,
             [unquote_value(hd(item))],
             &(&1 ++ [unquote_value(hd(item))])
           ), list}

        pair = Regex.run(~r/^(\w+):\s*(.*)$/, line, capture: :all_but_first) ->
          case pair do
            [key, ""] -> {Map.put(fields, key, []), key}
            [key, value] -> {Map.put(fields, key, unquote_value(value)), nil}
          end

        true ->
          {fields, list}
      end
    end)
    |> elem(0)
  end

  defp unquote_value(value) do
    value = String.trim(value)

    case Regex.run(~r/^"(.*)"$/, value, capture: :all_but_first) do
      [inner] -> String.replace(inner, ~s(\\"), ~s("))
      nil -> value
    end
  end
end
