defmodule RNewsWeb.SiteDispatch do
  @moduledoc """
  Routes a request to a customer's news site when its host is a site
  subdomain (`acme.<sites_domain>`) or a custom domain CNAMEd to us
  (`news.example.com`). Dashboard hosts fall through to `RNewsWeb.Router`.

  The address of an older Hindi site redirects (`RNewsWeb.Site.HindiHost`).

  Site requests never get a session cookie: the public sites are read-only.
  """
  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts), do: RNewsWeb.Site.HindiHost.call(conn) || dispatch(conn)

  defp dispatch(conn) do
    case RNews.Sites.site_for_host(conn.host) do
      nil ->
        conn

      site ->
        conn
        |> assign(:current_site, site)
        |> RNewsWeb.SiteRouter.call(RNewsWeb.SiteRouter.init([]))
        |> halt()
    end
  end
end
