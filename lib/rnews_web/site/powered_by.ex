defmodule RNewsWeb.Site.PoweredBy do
  @moduledoc """
  The anchor text of the "Powered by" link in every news site's footer, except
  that of our own (slug `www`), which does not link to the dashboard's host.

  Each page gets one keyword, chosen by hashing the site's id and the page's
  canonical path, so a page always shows the same text while the text varies
  across pages and sites. The id rather than the host is hashed so a site
  keeps its anchors when its custom domain is verified.

  The choice uses rendezvous hashing (the keyword with the highest hash for
  the page wins): adding a keyword moves only the pages it now wins, about
  one in N, and removing one moves only the pages that had it.
  """

  @keywords [
    "AI news aggregator",
    "AI news curation",
    "AI news reader",
    "AI news feed",
    "AI powered news aggregator",
    "personalized AI news",
    "AI industry news tracker",
    "AI news monitoring tool",
    "best AI news aggregator",
    "AI content curation tool",
    "AI news summary",
    "AI daily news briefing",
    "AI newsletter generator",
    "automated news digest",
    "AI news summarizer",
    "AI executive briefing",
    "AI curated newsletter",
    "automated industry newsletter",
    "AI news digest app",
    "RSS to newsletter AI",
    "AI market intelligence",
    "AI competitive intelligence",
    "AI competitor monitoring",
    "AI media monitoring",
    "AI market research tool",
    "AI trend tracking software",
    "AI brand monitoring",
    "AI press monitoring",
    "AI business intelligence news",
    "automated competitor news alerts",
    "AI financial news",
    "AI stock news",
    "AI sales trigger alerts",
    "AI account intelligence",
    "AI buying signals",
    "AI earnings call summary",
    "AI regulatory news tracking",
    "AI supply chain news alerts",
    "AI M&A news tracker",
    "AI prospect news alerts",
    "AI news API",
    "free AI news aggregator",
    "cheap AI news API",
    "AI news scraping",
    "automated news generation",
    "AI news bot",
    "AI news alerts Slack",
    "affordable media monitoring tool",
    "AI RSS reader",
    "AI news for business"
  ]

  def keywords, do: @keywords

  @doc "The anchor text for `path` (a site-relative path like `/es/article/x`) on `site`."
  def anchor_text(%{id: site_id}, path) when is_binary(path) do
    key = "#{site_id}|#{normalize(path)}|"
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
