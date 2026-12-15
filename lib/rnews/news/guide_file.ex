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
  page its address, and the heading that repeats the title is left out. The
  dashboard's guide editor (`RNewsWeb.GuideLive.Form`) imports such files too,
  and plain Markdown without front matter.
  """

  @doc "The guide in the file's text, or an error that says what is missing."
  def parse(text) do
    case read(text) do
      %{name: name, title: title, summary: summary, keywords: [_ | _]} = guide
      when name != nil and title != nil and summary != nil ->
        {:ok, guide}

      _ ->
        {:error, "needs front matter with tag, title, meta_description and target_keywords"}
    end
  end

  @doc """
  What the file's text has of a guide, with nil (or no keywords) for the rest.
  Without front matter, a heading on the first line is the title.
  """
  def read(text) do
    {fields, body} =
      case String.split(text, ~r/^---\s*$/m, parts: 3) do
        [before, front, body] ->
          if String.trim(before) == "", do: {front_matter(front), body}, else: {%{}, text}

        _ ->
          {%{}, text}
      end

    body = String.trim(body)
    heading = Regex.run(~r/\A#\s+([^\n]+)/, body, capture: :all_but_first)

    %{
      name: blank_nil(fields["tag"]),
      title: blank_nil(fields["title"]) || (heading && String.trim(hd(heading))),
      summary: blank_nil(fields["meta_description"] || fields["summary"]),
      keywords: List.wrap(fields["target_keywords"] || fields["keywords"]),
      body:
        if(heading,
          do: body |> String.replace(~r/\A#\s[^\n]*\n*/, "") |> String.trim(),
          else: body
        )
    }
  end

  defp blank_nil(value) when is_binary(value),
    do: if(String.trim(value) == "", do: nil, else: value)

  defp blank_nil(_), do: nil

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
