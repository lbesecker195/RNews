defmodule RNewsWeb.SiteRouter do
  @moduledoc """
  Routes for customers' public news sites. Reached through
  `RNewsWeb.SiteDispatch`, which has already put the site in
  `conn.assigns.current_site`.

  English lives at the root (`/`, `/category/:category`, `/article/:slug`)
  and every translation under its locale (`/es`, `/es/category/...`).
  """
  use RNewsWeb, :router

  pipeline :site do
    plug :accepts, ["html"]
    plug :put_root_layout, html: {RNewsWeb.SiteLayouts, :root}
    plug :put_secure_browser_headers
  end

  pipeline :site_api do
    plug :accepts, ["json"]
    plug RNewsWeb.Plugs.CORS
  end

  scope "/api", RNewsWeb.Site do
    pipe_through :site_api

    get "/categories", ApiController, :categories
    get "/categories/:category/articles", ApiController, :articles
  end

  scope "/", RNewsWeb.Site do
    get "/sitemap.xml", SitemapController, :index
    get "/sitemaps/:file", SitemapController, :show
  end

  scope "/", RNewsWeb.Site do
    pipe_through :site

    get "/", PageController, :home
    get "/category/:category", PageController, :category
    get "/article/:slug", PageController, :article
    get "/:locale", PageController, :home
    get "/:locale/category/:category", PageController, :category
    get "/:locale/article/:slug", PageController, :article
    get "/*path", PageController, :not_found
  end
end
