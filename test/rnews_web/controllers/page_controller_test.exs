defmodule RNewsWeb.PageControllerTest do
  use RNewsWeb.ConnCase

  test "GET /", %{conn: conn} do
    conn = get(conn, ~p"/")
    html = html_response(conn, 200)
    assert html =~ ~s(<a href="">A news site that writes itself)
    assert html =~ ~s(id="pricing")
    assert html =~ "$29 a month"
    assert html =~ "English, plus up to 2 more languages you choose"
  end

  test "the home page invites Enterprise customers to talk, and gives no numbers", %{conn: conn} do
    page = conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()
    card = LazyHTML.query(page, "#plan-enterprise")

    assert [_] =
             card
             |> LazyHTML.query(~s(a[href^="mailto:enterprise@example.com"]))
             |> Enum.to_list()

    refute LazyHTML.text(card) =~ ~r/\d/
    refute LazyHTML.text(page) =~ ~r/twenty|\b2[34]\b|1,000/
  end
end
