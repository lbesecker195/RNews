defmodule RNewsWeb.Site.MissingPage do
  @moduledoc """
  Where a reader goes from an address the site has no page for: the category
  the address names, or the front page when it names none. Both are in the
  language of the address, or in English if the site does not publish in it.

      /es/science/no-such-story/2026-12-11  ->  /es/category/science
      /blog/latest-crypto-news.html         ->  /category/crypto
      /about-the-team                       ->  /

  Requests for files (`/logo.png`, `/.env`) and the API have no such page. A
  web page would be a wrong answer to them.
  """
  alias RNewsWeb.Site.Paths

  # Endings that addresses of pages have on other sites.
  @page_endings ~w(htm html php asp aspx jsp)

  # Category slugs that are ordinary words inside a longer address: "/about-us".
  @ordinary_words ~w(it us)

  @doc "The path to redirect to, or nil if the address is not one of a page."
  def path(segments, categories, locales) do
    if page?(segments) do
      {locale, rest} = split_locale(segments, locales)

      case category(rest, categories) do
        nil -> Paths.home_path(locale)
        category -> Paths.category_path(locale, category.slug)
      end
    end
  end

  @doc "Is this the address of a page, and not of a file or of the API?"
  def page?(["api" | _]), do: false

  def page?(segments) do
    Enum.all?(segments, &(String.valid?(&1) and not String.starts_with?(&1, "."))) and
      case Regex.run(~r/\.([a-z][a-z0-9]{0,5})$/i, List.last(segments) || "") do
        [_, ending] -> String.downcase(ending) in @page_endings
        nil -> true
      end
  end

  defp split_locale([first | rest] = segments, locales) do
    if first in locales, do: {first, rest}, else: {RNews.Locales.source(), segments}
  end

  defp split_locale([], _locales), do: {RNews.Locales.source(), []}

  @doc """
  The category that an address names, or nil.

  A part of the address that is a category's slug, now or before it was
  renamed, says more than a category's slug among the words of a headline.
  """
  def category(segments, categories) do
    names =
      Enum.map(segments, fn segment ->
        segment
        |> String.replace(~r/\.(#{Enum.join(@page_endings, "|")})$/i, "")
        |> RNews.Slug.slugify(300)
      end)

    renamed = Enum.sort_by(categories, & &1.updated_at, {:desc, DateTime})

    Enum.find_value(names, fn name -> Enum.find(categories, &(&1.slug == name)) end) ||
      Enum.find_value(names, fn name -> Enum.find(renamed, &(name in &1.old_slugs)) end) ||
      Enum.find_value(names, &mentioned(&1, categories))
  end

  # The category whose slug comes first among the words of `name`.
  defp mentioned(name, categories) do
    categories
    |> Enum.reject(&(&1.slug in @ordinary_words))
    |> Enum.flat_map(fn category ->
      case :binary.match("-#{name}-", "-#{category.slug}-") do
        {position, _length} -> [{position, category}]
        :nomatch -> []
      end
    end)
    |> Enum.min_by(&elem(&1, 0), fn -> {nil, nil} end)
    |> elem(1)
  end
end
