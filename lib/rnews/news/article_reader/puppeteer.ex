defmodule RNews.News.ArticleReader.Puppeteer do
  @moduledoc """
  Reads articles with `priv/crawler/extract.mjs`, a Node script that loads
  each URL in headless Chrome with JavaScript on and extracts the article
  text with Mozilla's Readability. Running JavaScript matters for Google
  News links: their page forwards the browser to the publisher.

  Install the script's dependencies (and Puppeteer's Chrome) with
  `mix crawler.setup`.

  Options, under `config :rnews, RNews.News.ArticleReader.Puppeteer`:

    * `:node` - the `node` executable (default: found on `PATH`)
    * `:min_words` - shortest article text accepted (default 150)
    * `:page_timeout` - milliseconds allowed per URL (default 30_000)
    * `:budget` - milliseconds allowed for the whole call (default 120_000)
  """

  @behaviour RNews.News.ArticleReader

  require Logger

  # About 15k tokens. Longer pages are cut off rather than sent whole to Claude.
  @max_chars 60_000

  @impl true
  def read([]), do: {:error, "no article links to read"}

  def read(urls) do
    config = Application.get_env(:rnews, __MODULE__, [])
    budget = Keyword.get(config, :budget, 120_000)

    args =
      [
        script(),
        "--min-words",
        to_string(Keyword.get(config, :min_words, 150)),
        "--timeout",
        to_string(Keyword.get(config, :page_timeout, 30_000)),
        "--budget",
        to_string(budget)
      ] ++ urls

    with {:ok, node} <- node_executable(config) do
      task = Task.async(fn -> System.cmd(node, args, stderr_to_stdout: true) end)

      # The script stops itself at `budget`; this is a backstop.
      case Task.yield(task, budget + 15_000) || Task.shutdown(task, :brutal_kill) do
        {:ok, {output, _status}} -> parse(output)
        nil -> {:error, "the crawler did not finish in time"}
      end
    end
  end

  defp script, do: Application.app_dir(:rnews, "priv/crawler/extract.mjs")

  defp node_executable(config) do
    case Keyword.get(config, :node) || System.find_executable("node") do
      nil -> {:error, "Node.js is not installed, so articles cannot be read"}
      node -> {:ok, node}
    end
  end

  defp parse(output) do
    lines = output |> String.split("\n", trim: true) |> Enum.reverse()

    case Enum.find_value(lines, &decode_result/1) do
      %{"ok" => true} = result ->
        log_failures(result["errors"])
        {:ok, to_page(result)}

      %{"errors" => errors} ->
        # Errors without a URL are the crawler's own (Chrome failed to start, budget ran out).
        if Enum.all?(errors, & &1["url"]),
          do: {:reject, "could not read any outlet: " <> describe(errors)},
          else: {:error, "the crawler failed: " <> describe(errors)}

      nil ->
        {:error, "the crawler failed: " <> String.slice(List.first(lines) || "no output", 0, 300)}
    end
  end

  defp decode_result(line) do
    case Jason.decode(line) do
      {:ok, %{"ok" => ok} = result} when is_boolean(ok) -> result
      _ -> nil
    end
  end

  defp to_page(result) do
    text =
      result["paragraphs"]
      |> Enum.join("\n\n")
      |> String.slice(0, @max_chars)

    %{
      index: result["index"],
      url: result["url"],
      title: result["title"],
      site_name: result["site_name"],
      byline: result["byline"],
      text: text,
      word_count: result["word_count"]
    }
  end

  defp describe(errors), do: Enum.map_join(errors, "; ", & &1["error"])

  defp log_failures([]), do: :ok
  defp log_failures(nil), do: :ok
  defp log_failures(errors), do: Logger.info("Crawler skipped outlets: " <> describe(errors))
end
