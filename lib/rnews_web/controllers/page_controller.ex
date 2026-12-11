defmodule RNewsWeb.PageController do
  use RNewsWeb, :controller

  def home(conn, _params) do
    render(conn, :home, page_title: "Your own multilingual news site")
  end

  def robots(conn, _params), do: text(conn, "User-agent: *\nAllow: /\n")
end
