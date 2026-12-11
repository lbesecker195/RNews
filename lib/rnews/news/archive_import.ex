defmodule RNews.News.ArchiveImport do
  @moduledoc """
  Brings the articles of the older RNews1 app into a site, so they are served,
  linked and measured like the site's own.

  The input is JSON lines exported from the older app's `stories` table, one
  story in one language per line:

      psql -d rnews1 -qtA -c "SELECT row_to_json(s) FROM (SELECT translation_key,
        language, slug, category, headline, standfirst, body,
        to_char(issue_date, 'YYYY-MM-DD') AS issue_date, published_at,
        source_url, source_name, source_title
        FROM stories WHERE publication_id = '<the archive's id>') s"

  and run on the server with

      bin/rnews rpc 'RNews.News.ArchiveImport.run("www", "/path/to/stories.jsonl") |> IO.inspect()'

  Each story keeps its address, `/<language>/<category>/<slug>/<date>`: the
  same slug and category, and a publication time on its issue date (UTC). The
  English version becomes the article, and the languages the site translates
  into become its translations. Stories without an English version, in a
  category the site does not have, or whose slug another article uses, are
  skipped. A story that is already on the site gets the translations it lacks,
  so it is safe to run again, and worth it after the site adds a language.
  Category slugs the site had before a rename (`old_slugs`) count as its own.

  Their Markdown becomes the site's paragraphs: headings stay `## ` paragraphs
  and lists `- ` lines (see `RNewsWeb.Site.Interlinks`), and bold, italics,
  code and links become plain text.

  Each article is linked to related ones (`RNews.Workers.LinkArticle`, which
  costs nothing). It is not translated into the site's other languages, which
  would call Claude.
  """

  import Ecto.Query, warn: false

  alias RNews.{News, Repo}
  alias RNews.News.{Article, ArticleTranslation}
  alias RNews.Sites.{Category, Site}
  alias RNews.Workers.LinkArticle

  @source RNews.Locales.source()

  @doc "Imports the stories in the JSON lines file at `path` into the site `site_slug`."
  def run(site_slug, path) do
    site = Repo.get_by!(Site, slug: site_slug)

    stories =
      path
      |> File.stream!()
      |> Stream.map(&String.trim/1)
      |> Stream.reject(&(&1 == ""))
      |> Enum.map(&Jason.decode!/1)

    import_stories(site, stories)
  end

  @doc """
  Imports `stories` (maps with the exported columns as keys) into `site`.
  Returns how many articles and translations it added, and why it skipped any.
  """
  def import_stories(%Site{} = site, stories) do
    categories =
      for category <- Repo.all(from c in Category, where: c.site_id == ^site.id),
          slug <- [category.slug | category.old_slugs],
          into: %{},
          do: {slug, category}

    locales = site.translation_locales

    stories
    |> Enum.group_by(&(&1["translation_key"] || "#{&1["language"]}:#{&1["slug"]}"))
    |> Enum.sort_by(fn {key, [story | _]} -> {story["issue_date"], key} end)
    |> Enum.reduce(%{articles: 0, translations: 0, skipped: []}, fn {_key, group}, acc ->
      case import_group(site, categories, locales, group) do
        {:ok, articles, translations} ->
          %{
            acc
            | articles: acc.articles + articles,
              translations: acc.translations + translations
          }

        {:skip, reason} ->
          %{acc | skipped: [reason | acc.skipped]}
      end
    end)
    |> Map.update!(:skipped, &Enum.reverse/1)
  end

  defp import_group(site, categories, locales, group) do
    english = Enum.find(group, &(&1["language"] == @source))
    category = english && categories[String.downcase(english["category"] || "")]
    translations = Enum.filter(group, &(&1["language"] in locales))

    cond do
      article = imported(site, group) ->
        {:ok, 0, add_missing(article, translations)}

      is_nil(english) ->
        {:skip, "#{hd(group)["slug"]}: no English version"}

      is_nil(category) ->
        {:skip, "#{english["slug"]}: the site has no category #{inspect(english["category"])}"}

      slug_taken?(site, english["slug"]) ->
        {:skip, "#{english["slug"]}: already on the site"}

      true ->
        insert(category, english, translations)
    end
  end

  # The article this story became when it was imported before: the one with its
  # slug and its issue date.
  defp imported(site, [story | _]) do
    article = Repo.get_by(Article, site_id: site.id, slug: story["slug"])

    if article && Date.to_iso8601(DateTime.to_date(article.published_at)) == story["issue_date"],
      do: article
  end

  defp add_missing(article, translations) do
    have =
      Repo.all(from t in ArticleTranslation, where: t.article_id == ^article.id, select: t.locale)

    missing = Enum.reject(translations, &(&1["language"] in have))
    Enum.each(missing, &put_translation(article, &1))
    length(missing)
  end

  defp slug_taken?(site, slug) do
    Repo.exists?(
      from a in Article,
        where: a.site_id == ^site.id and (a.slug == ^slug or a.old_slug == ^slug)
    )
  end

  defp insert(category, english, translations) do
    {:ok, result} =
      Repo.transaction(fn ->
        article =
          %Article{site_id: category.site_id, category_id: category.id, slug: english["slug"]}
          |> Article.changeset(%{
            title: plain(english["headline"]),
            summary: plain(english["standfirst"]),
            body: body(english["body"]),
            source_url: english["source_url"],
            source_title: english["source_title"],
            source_name: english["source_name"],
            published_at: published_at(english)
          })
          |> Repo.insert!()

        Enum.each(translations, &put_translation(article, &1))
        {:ok, _job} = LinkArticle.enqueue(article)
        {:ok, 1, length(translations)}
      end)

    result
  end

  defp put_translation(article, story) do
    {:ok, _} =
      News.put_translation(article, story["language"], %{
        title: plain(story["headline"]),
        summary: plain(story["standfirst"]),
        body: body(story["body"])
      })
  end

  # On the issue date, which is in the address: the story's own time when it
  # falls on that day in UTC, noon otherwise.
  defp published_at(%{"issue_date" => date} = story) do
    day = Date.from_iso8601!(date)

    with at when is_binary(at) <- story["published_at"],
         {:ok, at, _offset} <- DateTime.from_iso8601(at),
         ^day <- DateTime.to_date(at) do
      DateTime.truncate(at, :second)
    else
      _ -> DateTime.new!(day, ~T[12:00:00])
    end
  end

  @doc """
  The older app's Markdown as the site's paragraphs. A heading that runs into
  its paragraph without a blank line is split from it.
  """
  def body(markdown) do
    (markdown || "")
    |> String.replace("\r\n", "\n")
    |> String.split(~r/\n{2,}/)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.flat_map(&block/1)
    |> Enum.reject(&(&1 in ["", "## "]))
    |> Enum.join("\n\n")
  end

  defp block(text) do
    [first | rest] = lines = String.split(text, "\n")

    cond do
      # Some headings end with an anchor: "## How it works {#how-it-works}".
      heading = Regex.run(~r/^#+\s+(.*?)(?:\s*\{#[^}]*\})?\s*$/u, first) ->
        ["## " <> plain(List.last(heading)) | block_or_none(rest)]

      Regex.match?(~r/^>\s?/, text) ->
        [lines |> Enum.map_join(" ", &String.replace(&1, ~r/^>\s?/, "")) |> plain()]

      Enum.all?(lines, &(&1 =~ ~r/^\s*[-*]\s+/)) ->
        [Enum.map_join(lines, "\n", &("- " <> plain(String.replace(&1, ~r/^\s*[-*]\s+/, ""))))]

      Enum.all?(lines, &(&1 =~ ~r/^\s*\d+[.)]\s+/)) ->
        [
          lines
          |> Enum.with_index(1)
          |> Enum.map_join("\n", fn {line, n} ->
            "#{n}. " <> plain(String.replace(line, ~r/^\s*\d+[.)]\s+/, ""))
          end)
        ]

      true ->
        [plain(text)]
    end
  end

  defp block_or_none([]), do: []
  defp block_or_none(lines), do: lines |> Enum.join("\n") |> String.trim() |> block()

  # Markdown links, bold, italics and code lose their marks, and lines are
  # joined. Unmatched asterisks, which the older app showed as they were, go.
  defp plain(text) do
    (text || "")
    |> String.replace(~r/\[([^\]]+)\]\((https?:\/\/[^\s)]+)\)/, "\\1")
    |> String.replace(~r/\*\*([^*]+)\*\*/, "\\1")
    |> String.replace(~r/(^|[^*])\*([^*\n]+)\*/, "\\1\\2")
    |> String.replace("*", "")
    |> String.replace(~r/(^|[^\p{L}\p{N}_])_([^_\n]+)_(?![\p{L}\p{N}_])/u, "\\1\\2")
    |> String.replace(~r/`([^`]+)`/, "\\1")
    |> String.replace(~r/[ \t\r\n]+/, " ")
    |> String.trim()
  end
end
