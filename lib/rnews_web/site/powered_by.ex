defmodule RNewsWeb.Site.PoweredBy do
  @moduledoc """
  The anchor text of the "Powered by" link in every news site's footer, ours
  (slug `www`) included.

  Every site's home page, in each language, has the same text. The sections of
  our own sites have a keyword about their topic that many people search for.
  All other pages take theirs from a list.

  The keywords of the list, each of three to five words and each a search that
  app.rnews1.com answers, are in `priv/powered_by_keywords.csv` with a guess
  at each one's monthly searches. The guesses are not used here. None
  mentions SEO.

  Each of those pages gets one keyword, chosen by hashing the site's id and the page's
  canonical path, so a page always shows the same text while the text varies
  across pages and sites. The id rather than the host is hashed so a site
  keeps its anchors when its custom domain is verified.

  The choice uses rendezvous hashing (the keyword with the highest hash for
  the page wins): adding a keyword moves only the pages it now wins, about
  one in N, and removing one moves only the pages that had it. The order of
  the file does not matter.
  """

  alias RNews.Locales

  @home "AI News Article Generator"

  # By category slug, on any site.
  @shared_sections %{
    "ai" => "AI news generator",
    "business" => "AI stock news generator",
    "compliance" => "AI regulatory news generator",
    "cosmic" => "AI space news generator",
    "crypto" => "AI crypto news generator",
    "entertainment" => "AI entertainment news generator",
    "health" => "AI health news generator",
    "international" => "AI world news generator",
    "science" => "AI science news generator",
    "sports" => "AI sports news generator",
    "technology" => "AI tech news generator",
    "usa" => "AI US news generator"
  }

  # By site slug: elsewhere, a section called "alternatives" is about something else.
  @own_sections %{
    "csuitenecessities" => %{
      "ceos" => "AI CEO news generator",
      "cros" => "AI sales news generator",
      "ctos" => "AI enterprise news generator",
      "cfos-coos" => "AI financial news generator"
    },
    "seriouslysimpleanalytics" => %{
      "google-analytics" => "AI analytics news generator",
      "alternatives" => "AI web analytics news generator",
      "ai-crawlers" => "AI bot news generator",
      "ai-agents" => "AI agent news generator",
      "data-stack" => "AI data news generator"
    }
  }

  @file_path Path.expand("../../../priv/powered_by_keywords.csv", __DIR__)
  @external_resource @file_path

  @keywords @file_path
            |> File.read!()
            |> String.split("\n", trim: true)
            |> tl()
            |> Enum.map(&(&1 |> String.split(",") |> hd()))

  @doc "The keywords for pages other than home pages and our own sites' sections."
  def keywords, do: @keywords

  @doc "The anchor text for `path` (a site-relative path like `/es/article/x`) on `site`."
  def anchor_text(%{id: site_id} = site, path) when is_binary(path) do
    path = normalize(path)

    case page(path) do
      :home -> @home
      {:section, slug} -> section(site, slug) || from_list(site_id, path)
      :other -> from_list(site_id, path)
    end
  end

  defp page(path) do
    case String.split(path, "/", trim: true) do
      [] -> :home
      ["category", slug] -> {:section, slug}
      [_locale, "category", slug] -> {:section, slug}
      # A tag's page has one segment too, like "/bitcoin".
      [segment] -> if segment in Locales.translations(), do: :home, else: :other
      _ -> :other
    end
  end

  defp section(site, slug) do
    @own_sections[Map.get(site, :slug)][slug] || @shared_sections[slug]
  end

  defp from_list(site_id, path) do
    key = "#{site_id}|#{path}|"
    Enum.max_by(@keywords, &:erlang.phash2(key <> &1))
  end

  # "/es/" and "/es" are the same page; the query string never matters.
  defp normalize(path) do
    case path |> String.split(["?", "#"], parts: 2) |> hd() |> String.trim_trailing("/") do
      "" -> "/"
      trimmed -> trimmed
    end
  end
end
