defmodule RNewsWeb.CacheBodyReader do
  @moduledoc """
  Keeps the raw request body of the Stripe webhook so its signature can be
  checked. Stripe signs the exact bytes it sent, and re-encoding the parsed
  params would change them. Only that path is cached; every other body is
  dropped once parsed.
  """

  @cached ["/webhooks/stripe"]

  def read_body(conn, opts) do
    {:ok, body, conn} = Plug.Conn.read_body(conn, opts)

    if conn.request_path in @cached,
      do: {:ok, body, Plug.Conn.assign(conn, :raw_body, body)},
      else: {:ok, body, conn}
  end
end
