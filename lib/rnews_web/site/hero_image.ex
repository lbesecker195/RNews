defmodule RNewsWeb.Site.HeroImage do
  @moduledoc """
  The picture at the top of an article, or of the guide on a tag's page. Each
  category below has five in `priv/static/images/heroes`, and the address of the
  English page picks one, so it looks random but is the same in every language.
  """

  @categories ~w(ai business compliance cosmic crypto entertainment health
                 international science sports technology usa)
  @per_category 5

  @doc """
  The image for an article or guide of this category whose English page is at
  `path`, as the paths of its files, or nil when the category has none.
  """
  def for_path(%{slug: category}, path) when category in @categories do
    name = "#{category}-#{:erlang.phash2(path, @per_category) + 1}"

    %{
      large: static_path(name <> "-1600.webp"),
      small: static_path(name <> "-800.webp"),
      # Some apps that preview links cannot read WebP.
      share: static_path(name <> "-1200.jpg")
    }
  end

  def for_path(_category, _path), do: nil

  @doc "The names of all images, without size and file type."
  def names, do: for(c <- @categories, n <- 1..@per_category, do: "#{c}-#{n}")

  defp static_path(file), do: RNewsWeb.Endpoint.static_path("/images/heroes/" <> file)
end
