defmodule RNewsWeb.Site.Paths do
  @moduledoc "Locale-aware paths for the public news sites (checked against `RNewsWeb.SiteRouter`)."
  use Phoenix.VerifiedRoutes, router: RNewsWeb.SiteRouter, endpoint: RNewsWeb.Endpoint

  @source RNews.Locales.source()

  def home_path(@source), do: ~p"/"
  def home_path(locale), do: ~p"/#{locale}"

  def category_path(@source, slug), do: ~p"/category/#{slug}"
  def category_path(locale, slug), do: ~p"/#{locale}/category/#{slug}"

  @doc "A category's articles of one month, given any day in it: `/category/crypto/2026-12`."
  def archive_path(@source, slug, %Date{} = date), do: ~p"/category/#{slug}/#{month(date)}"

  def archive_path(locale, slug, %Date{} = date),
    do: ~p"/#{locale}/category/#{slug}/#{month(date)}"

  defp month(date), do: Calendar.strftime(date, "%Y-%m")

  def tag_path(@source, slug), do: ~p"/#{slug}"
  def tag_path(locale, slug), do: ~p"/#{locale}/#{slug}"

  @doc "An article's address: `/en/crypto/<headline>/2026-12-11`. Its category must be loaded."
  def article_path(locale, %{slug: slug, category: %{slug: category}, published_at: time}) do
    date = time |> DateTime.to_date() |> Date.to_iso8601()
    ~p"/#{locale}/#{category}/#{slug}/#{date}"
  end

  def rss_path(@source), do: ~p"/rss.xml"
  def rss_path(locale), do: ~p"/#{locale}/rss.xml"

  @doc "The feed of a category."
  def rss_path(@source, slug), do: ~p"/category/#{slug}/rss.xml"
  def rss_path(locale, slug), do: ~p"/#{locale}/category/#{slug}/rss.xml"

  @doc "The sitemap of a language. The one named `news` has the last two days' articles."
  def sitemap_path(locale), do: ~p"/sitemaps/#{locale <> ".xml"}"

  def articles_api_path(category_slug), do: ~p"/api/categories/#{category_slug}/articles"
end
