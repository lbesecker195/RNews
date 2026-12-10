defmodule RNews.Slug do
  @moduledoc "Turns arbitrary text into a URL-safe, lowercase slug."

  @doc """
  ## Examples

      iex> RNews.Slug.slugify("Électric Vehicles & AI!")
      "electric-vehicles-ai"

  """
  def slugify(text, max_length \\ 80)

  def slugify(text, max_length) when is_binary(text) do
    text
    |> String.normalize(:nfd)
    |> String.replace(~r/\p{Mn}/u, "")
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
    |> String.slice(0, max_length)
    |> String.trim("-")
  end

  def slugify(_, _), do: ""
end
