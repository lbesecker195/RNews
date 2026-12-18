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
    "business" => "AI stock news",
    "compliance" => "AI regulatory news",
    "cosmic" => "AI space news",
    "crypto" => "AI crypto news",
    "entertainment" => "AI entertainment news",
    "health" => "AI health news",
    "international" => "AI world news",
    "science" => "AI science news",
    "sports" => "AI sports news",
    "technology" => "AI tech news",
    "usa" => "AI US news"
  }

  # By site slug: elsewhere, a section called "alternatives" is about something else.
  @own_sections %{
    "csuitenecessities" => %{
      "ceos" => "AI CEO news",
      "cros" => "AI sales news",
      "ctos" => "enterprise AI news",
      "cfos-coos" => "AI financial news"
    },
    "seriouslysimpleanalytics" => %{
      "google-analytics" => "AI analytics news",
      "alternatives" => "web analytics news",
      "ai-crawlers" => "AI bot news",
      "ai-agents" => "AI agent news",
      "data-stack" => "AI data news"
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
