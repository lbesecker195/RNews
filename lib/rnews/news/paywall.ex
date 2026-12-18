defmodule RNews.News.Paywall do
  @moduledoc """
  The news sites whose stories are never opened, because they show only a blurb
  to those without a subscription. They are listed in `priv/paywalled_sites.txt`.

  A single subscribers' page on another site is recognised when it is read:
  `priv/crawler/extract.mjs` turns down pages that publishers mark as such.
  """

  @file_path Path.expand("../../../priv/paywalled_sites.txt", __DIR__)
  @external_resource @file_path

  @sites @file_path
         |> File.read!()
         |> String.split("\n", trim: true)
         |> Enum.reject(&String.starts_with?(&1, "#"))
         |> MapSet.new()

  @doc "The domains on the list."
  def sites, do: @sites

  @doc """
  Whether stories at this domain are behind a paywall.

      iex> RNews.News.Paywall.site?("www.wsj.com")
      true

      iex> RNews.News.Paywall.site?("news.bloomberglaw.com")
      true

      iex> RNews.News.Paywall.site?("minnesotalawreview.com")
      false

  """
  def site?(nil), do: false

  def site?(domain) do
    domain
    |> String.downcase()
    |> String.split(".")
    |> parents()
    |> Enum.any?(&MapSet.member?(@sites, &1))
  end

  # "a.b.com" -> ["a.b.com", "b.com", "com"]
  defp parents([]), do: []
  defp parents([_ | rest] = labels), do: [Enum.join(labels, ".") | parents(rest)]
end
