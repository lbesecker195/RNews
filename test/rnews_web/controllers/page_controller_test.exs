defmodule RNewsWeb.PageControllerTest do
  use RNewsWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    html = html_response(conn, 200)
    assert html =~ ~s(<a href="">A news site that writes itself)
    assert html =~ ~s(id="pricing")
    assert html =~ "$50,000 a month"
  end
end
