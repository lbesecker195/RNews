defmodule RNewsWeb.API.TLSController do
  @moduledoc """
  The "ask" endpoint for on-demand TLS (Caddy `on_demand_tls { ask ... }`):
  answers 200 only for hosts that belong to a news site, so certificates are
  issued for customers' CNAMEd domains and nothing else.
  """
  use RNewsWeb, :controller

  def show(conn, %{"domain" => domain}) do
    if RNews.Sites.site_for_host(domain),
      do: send_resp(conn, 200, "ok"),
      else: send_resp(conn, 404, "unknown domain")
  end

  def show(conn, _params), do: send_resp(conn, 400, "domain is required")
end
