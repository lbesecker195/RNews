defmodule RNewsWeb.Site.ApiController do
  @moduledoc "The article API on a news site's own host."
  use RNewsWeb, :controller

  alias RNews.Sites

  def categories(conn, _params) do
    site = conn.assigns.current_site

    conn
    |> put_view(json: RNewsWeb.ArticleJSON)
    |> render(:categories, site: site, categories: Sites.list_public_categories(site))
  end

  def articles(conn, %{"category" => slug} = params) do
    RNewsWeb.ArticleAPI.respond(conn, conn.assigns.current_site, slug, params)
  end
end
