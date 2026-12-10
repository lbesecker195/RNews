defmodule RNewsWeb.PageController do
  use RNewsWeb, :controller

  def home(conn, _params) do
    render(conn, :home, page_title: "Your own multilingual news site")
  end
end
