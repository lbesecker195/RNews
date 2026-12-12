defmodule RNewsWeb.PageController do
  use RNewsWeb, :controller

  def home(conn, _params) do
    render(conn, :home,
      page_title: "AI news site that writes itself, on your domain",
      page_description:
        "Choose your topics. RNews finds the stories, writes original articles from the facts, translates them and publishes them on your own domain.",
      canonical_url: url(~p"/"),
      share_image: url(~p"/images/share.jpg")
    )
  end

  def robots(conn, _params), do: text(conn, "User-agent: *\nAllow: /\n")
end
