defmodule RNewsWeb.Site.PoweredBy do
  @moduledoc """
  The anchor text of the "Powered by" link in every news site's footer, ours
  (slug `www`) included.

  The keywords, each of three to five words and each a search that
  app.rnews1.com answers, are in `priv/powered_by_keywords.csv` with a guess
  at each one's monthly searches. The guesses are not used here. None
  mentions SEO.

  Each page gets one keyword, chosen by hashing the site's id and the page's
  canonical path, so a page always shows the same text while the text varies
  across pages and sites. The id rather than the host is hashed so a site
  keeps its anchors when its custom domain is verified.

  The choice uses rendezvous hashing (the keyword with the highest hash for
  the page wins): adding a keyword moves only the pages it now wins, about
  one in N, and removing one moves only the pages that had it. The order of
  the file does not matter.
  """

  @file_path Path.expand("../../../priv/powered_by_keywords.csv", __DIR__)
  @external_resource @file_path

  @keywords @file_path
            |> File.read!()
            |> String.split("\n", trim: true)
            |> tl()
            |> Enum.map(&(&1 |> String.split(",") |> hd()))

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
