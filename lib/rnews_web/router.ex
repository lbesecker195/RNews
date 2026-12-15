defmodule RNewsWeb.Router do
  use RNewsWeb, :router

  import RNewsWeb.UserAuth

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {RNewsWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
    plug :fetch_current_scope_for_user
  end

  pipeline :api do
    plug :accepts, ["json"]
    plug RNewsWeb.Plugs.CORS
  end

  scope "/", RNewsWeb do
    pipe_through :browser

    get "/", PageController, :home
  end

  # Not a file in priv/static: each news site has its own, naming its sitemap.
  get "/robots.txt", RNewsWeb.PageController, :robots

  # Stripe's signed events (no session or CSRF: the signature is the check).
  scope "/webhooks", RNewsWeb do
    post "/stripe", StripeWebhookController, :create
  end

  scope "/api", RNewsWeb.API do
    pipe_through :api

    get "/v1/sites/:site/categories/:category/articles", ArticleController, :index
    get "/tls/allowed", TLSController, :show
  end

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:rnews, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).
    import Phoenix.LiveDashboard.Router

    scope "/dev" do
      pipe_through :browser

      live_dashboard "/dashboard", metrics: RNewsWeb.Telemetry
      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end

  ## Authentication routes

  scope "/", RNewsWeb do
    pipe_through [:browser, :require_authenticated_user]

    live_session :require_authenticated_user,
      on_mount: [{RNewsWeb.UserAuth, :require_authenticated}] do
      live "/users/settings", UserLive.Settings, :edit
      live "/users/settings/confirm-email/:token", UserLive.Settings, :confirm_email

      live "/dashboard", DashboardLive, :index
      live "/billing", BillingLive, :index
      live "/sites/new", SiteLive.Form, :new
      live "/sites/:id", SiteLive.Show, :show
      live "/sites/:id/settings", SiteLive.Form, :edit
      live "/sites/:site_id/categories/new", CategoryLive.Form, :new
      live "/sites/:site_id/categories/:id/edit", CategoryLive.Form, :edit
      live "/sites/:site_id/guides", GuideLive.Index, :index
      live "/sites/:site_id/guides/new", GuideLive.Form, :new
      live "/sites/:site_id/guides/:id/edit", GuideLive.Form, :edit
    end

    post "/users/update-password", UserSessionController, :update_password
  end

  scope "/", RNewsWeb do
    pipe_through [:browser]

    live_session :current_user,
      on_mount: [{RNewsWeb.UserAuth, :mount_current_scope}] do
      live "/users/register", UserLive.Registration, :new
      live "/users/log-in", UserLive.Login, :new
      live "/users/log-in/:token", UserLive.Confirmation, :new
    end

    post "/users/log-in", UserSessionController, :create
    delete "/users/log-out", UserSessionController, :delete
  end
end
