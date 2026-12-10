defmodule RNewsWeb.Plugs.CORS do
  @moduledoc """
  Lets any origin read the public article JSON, so customers can embed their
  headlines in other sites and apps. The API is read-only and serves only
  content that is already public.
  """
  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    conn
    |> put_resp_header("access-control-allow-origin", "*")
    |> put_resp_header("access-control-allow-methods", "GET, OPTIONS")
    |> put_resp_header("cache-control", "public, max-age=60")
  end
end
