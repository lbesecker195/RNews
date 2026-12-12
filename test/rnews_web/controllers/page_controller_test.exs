defmodule RNewsWeb.PageControllerTest do
  use RNewsWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    html = html_response(conn, 200)
    assert html =~ ~s(<a href="">A news site that writes itself)
    assert html =~ ~s(id="pricing")
    assert html =~ "$29 a month"
    assert html =~ "English, plus up to 2 more languages you choose"
    assert html =~ ~s(id="plan-enterprise")
    assert html =~ "English, plus up to 23 more languages"
    assert html =~ ~s(href="mailto:enterprise@example.com)
  end
end
