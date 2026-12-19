defmodule RNewsWeb.Site.XML do
  @moduledoc "What the sitemaps and feeds of a news site share."
  import Plug.Conn

  @doc "Sends `xml`, without its first line, as the response."
  def send(conn, xml) do
    conn
    |> put_resp_content_type("application/xml")
    |> send_resp(200, ~s(<?xml version="1.0" encoding="UTF-8"?>\n) <> xml)
  end

  @doc "Text as it may stand in an element or attribute. Control characters may not."
  def escape(text) do
    text
    |> String.replace(~r/[\x00-\x08\x0B\x0C\x0E-\x1F]/, "")
    |> Phoenix.HTML.html_escape()
    |> Phoenix.HTML.safe_to_string()
  end
end
