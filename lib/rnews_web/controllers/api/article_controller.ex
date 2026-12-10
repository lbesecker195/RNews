defmodule RNewsWeb.API.ArticleController do
  @moduledoc """
  The article API on the dashboard host, addressed by site slug:

      GET /api/v1/sites/:site/categories/:category/articles?limit=10&locale=es
  """
  use RNewsWeb, :controller

  alias RNews.Sites

  def index(conn, %{"site" => site_slug, "category" => category_slug} = params) do
    case Sites.get_site_by_slug(site_slug) do
      nil -> RNewsWeb.ArticleAPI.error(conn, :not_found, "no site #{inspect(site_slug)}")
      site -> RNewsWeb.ArticleAPI.respond(conn, site, category_slug, params)
    end
  end
end
