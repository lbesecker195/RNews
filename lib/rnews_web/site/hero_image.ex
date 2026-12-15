defmodule RNewsWeb.Site.HeroImage do
  @moduledoc """
  The picture at the top of an article, or of the guide on a tag's page. The
  address of the English page picks one of its category's pictures, so it looks
  random but is the same in every language.

  Some sites have pictures of their own, ten for each of their categories, in
  `priv/static/images/heroes/<site slug>`. A guide whose tag has no stories yet,
  so no category, gets any of them. Elsewhere, a category whose slug is one of
  the shared ones below gets one of its ten in `priv/static/images/heroes`.
  """

  @shared ~w(ai business compliance cosmic crypto entertainment health
             international science sports technology usa)
  @per_shared 10

  @own %{
    "csuitenecessities" => ~w(ceos cros ctos cfos-coos),
    "seriouslysimpleanalytics" =>
      ~w(google-analytics alternatives ai-crawlers ai-agents data-stack)
  }
  @per_own 10

  @doc """
  The image for an article or guide of this site and category whose English
  page is at `path`, as the paths of its files, or nil when the category has
  none.
  """
  def for_path(%{slug: site}, %{slug: category}, path) do
    cond do
      category in Map.get(@own, site, []) -> files("#{site}/#{category}", @per_own, path)
      category in @shared -> files(category, @per_shared, path)
      true -> nil
    end
  end

  def for_path(%{slug: site}, nil, path) when is_map_key(@own, site) do
    sets = for c <- @own[site], n <- 1..@per_own, do: "#{site}/#{c}-#{n}"
    sets |> Enum.at(:erlang.phash2(path, length(sets))) |> files()
  end

  def for_path(_site, _category, _path), do: nil

  defp files(set, count, path), do: files("#{set}-#{:erlang.phash2(path, count) + 1}")

  defp files(name) do
    %{
      large: static_path(name <> "-1600.webp"),
      small: static_path(name <> "-800.webp"),
      # Some apps that preview links cannot read WebP.
      share: static_path(name <> "-1200.jpg")
    }
  end

  @doc "The names of all images, as paths below the heroes directory, without size and file type."
  def names do
    shared = for c <- @shared, n <- 1..@per_shared, do: "#{c}-#{n}"
    own = for {site, cs} <- @own, c <- cs, n <- 1..@per_own, do: "#{site}/#{c}-#{n}"
    shared ++ own
  end

  defp static_path(file), do: RNewsWeb.Endpoint.static_path("/images/heroes/" <> file)
end
