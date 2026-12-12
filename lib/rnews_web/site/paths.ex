defmodule RNewsWeb.Site.Paths do
  @moduledoc "Locale-aware paths for the public news sites (checked against `RNewsWeb.SiteRouter`)."
  use Phoenix.VerifiedRoutes, router: RNewsWeb.SiteRouter, endpoint: RNewsWeb.Endpoint

  @source RNews.Locales.source()

  def home_path(@source), do: ~p"/"
  def home_path(locale), do: ~p"/#{locale}"

  def category_path(@source, slug), do: ~p"/category/#{slug}"
  def category_path(locale, slug), do: ~p"/#{locale}/category/#{slug}"

  def tag_path(@source, slug), do: ~p"/tag/#{slug}"
  def tag_path(locale, slug), do: ~p"/#{locale}/tag/#{slug}"

  @doc "An article's address: `/en/crypto/<headline>/2026-12-11`. Its category must be loaded."
  def article_path(locale, %{slug: slug, category: %{slug: category}, published_at: time}) do
    date = time |> DateTime.to_date() |> Date.to_iso8601()
    ~p"/#{locale}/#{category}/#{slug}/#{date}"
  end

  def sitemap_path(locale), do: ~p"/sitemaps/#{locale <> ".xml"}"

  def articles_api_path(category_slug), do: ~p"/api/categories/#{category_slug}/articles"
end
