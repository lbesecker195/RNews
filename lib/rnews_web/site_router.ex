defmodule RNewsWeb.SiteRouter do
  @moduledoc """
  Routes for customers' public news sites. Reached through
  `RNewsWeb.SiteDispatch`, which has already put the site in
  `conn.assigns.current_site`.

  English lives at the root (`/`, `/category/:category`, `/bitcoin` for a tag)
  and every translation under its locale (`/es`, `/es/category/...`,
  `/es/bitcoin`). Articles have the locale first in
  every language, as they did on the older RNews1 (`/en/crypto/:slug/2026-12-11`).
  A category has an archive of each month (`/category/crypto/2026-12`).
  A renamed category's old pages, and its articles' old addresses, redirect.
  Any other address leads to a category or the front page
  (`RNewsWeb.Site.MissingPage`).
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
    get "/robots.txt", SitemapController, :robots
    get "/sitemap.xml", SitemapController, :index
    get "/sitemaps/:file", SitemapController, :show
    get "/indexnow-:key", SitemapController, :indexnow_key

    get "/rss.xml", FeedController, :show
    get "/category/:category/rss.xml", FeedController, :show
    get "/:locale/rss.xml", FeedController, :show
    get "/:locale/category/:category/rss.xml", FeedController, :show
  end

  scope "/", RNewsWeb.Site do
    pipe_through :site

    get "/", PageController, :home
    get "/category/:category", PageController, :category
    get "/:locale/category/:category", PageController, :category
    get "/category/:category/:month", PageController, :archive
    get "/:locale/category/:category/:month", PageController, :archive
    get "/:locale/:category/:slug/:date", PageController, :article

    # Where articles and tags were until December 2026. These redirect.
    get "/article/:slug", PageController, :article
    get "/:locale/article/:slug", PageController, :article
    get "/tag/:tag", PageController, :tag
    get "/:locale/tag/:tag", PageController, :tag

    # The older RNews1's first addresses had no date. These redirect too.
    get "/:locale/:category/:slug", PageController, :article

    get "/:locale_or_tag", PageController, :home_or_tag
    get "/:locale/:tag", PageController, :tag

    get "/*path", PageController, :not_found
  end
end
