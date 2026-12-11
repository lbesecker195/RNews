defmodule RNews.FakeArticleReader do
  @moduledoc """
  Article pages for tests, with no browser or network. Set them in the test
  process with `put/1`:

    * a map from URL to a page (a map with any of `:title`, `:text`,
      `:site_name`), to an error string when it cannot be read, or to
      `{:error, reason}` when the reader itself fails, or
    * a function that takes a URL and returns either.

  Processes started from the test (`$callers`) see the same pages.
  """
  @behaviour RNews.News.ArticleReader

  def put(pages), do: Process.put(__MODULE__, pages)

  @impl true
  def read(urls) do
    pages = lookup()

    urls
    |> Enum.with_index()
    |> Enum.reduce_while({:reject, "could not read any outlet: no URLs"}, fn {url, index}, _acc ->
      case answer(pages, url) do
        page when is_map(page) ->
          {:halt, {:ok, to_page(page, index)}}

        reason when is_binary(reason) ->
          {:cont, {:reject, "could not read any outlet: " <> reason}}

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
  end

  defp answer(pages, url) when is_function(pages, 1), do: pages.(url)
  defp answer(pages, url) when is_map(pages), do: Map.get(pages, url, "no fake page for #{url}")
  defp answer(nil, url), do: "no fake pages set (reading #{url})"

  defp to_page(page, index) do
    text = Map.get(page, :text, "Article text.")

    %{
      index: index,
      url: Map.get(page, :url, "https://publisher.example/#{index}"),
      title: Map.get(page, :title, "Original headline"),
      site_name: Map.get(page, :site_name),
      byline: nil,
      text: text,
      word_count: text |> String.split() |> length()
    }
  end

  defp lookup do
    case Process.get(__MODULE__) do
      nil ->
        Enum.find_value(Process.get(:"$callers", []), fn pid ->
          with {:dictionary, dictionary} <- Process.info(pid, :dictionary) do
            Keyword.get(dictionary, __MODULE__)
          end
        end)

      pages ->
        pages
    end
  end
end
