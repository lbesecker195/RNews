defmodule RNewsWeb.PageControllerTest do
  use RNewsWeb.ConnCase

  import RNews.AccountsFixtures

  defp home(conn), do: conn |> get(~p"/") |> html_response(200) |> LazyHTML.from_document()

  defp count(page, selector), do: page |> LazyHTML.query(selector) |> Enum.count()

  defp attribute(page, selector, name),
    do: page |> LazyHTML.query(selector) |> LazyHTML.attribute(name)

  test "the home page offers the standard plan and leads to registration", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)
    page = LazyHTML.from_document(html)

    assert html =~ ~s(<a href="">A news site that writes itself)
    assert page |> LazyHTML.query("#plan-standard") |> LazyHTML.text() =~ "$29 a month"
    assert html =~ "English, plus up to 2 more languages you choose"
    assert count(page, ~s(#plan-standard a[href="/users/register"])) == 1
    assert count(page, ~s(main > section:first-child a[href="/users/register"])) == 1
  end

  test "every link within the page has somewhere to go", %{conn: conn} do
    page = home(conn)

    for "#" <> id <- attribute(page, ~s(a[href^="#"]), "href"),
        do: assert(count(page, "##{id}") == 1)
  end

  test "the sample story can be read in each of its languages", %{conn: conn} do
    page = home(conn)

    assert attribute(page, "#sample input[checked]", "value") == ["en"]

    for locale <- attribute(page, "#sample input", "value") do
      assert count(page, ~s(#sample div[lang="#{locale}"])) == 1
      assert count(page, ~s(#steps li[lang="#{locale}"])) == 1
    end
  end

  test "the home page invites Enterprise customers to talk, and gives no numbers", %{conn: conn} do
    page = home(conn)
    card = LazyHTML.query(page, "#plan-enterprise")

    assert count(card, ~s(a[href^="mailto:enterprise@example.com"])) == 1
    refute LazyHTML.text(card) =~ ~r/\d/
    refute LazyHTML.text(page) =~ ~r/twenty|\b2[34]\b|1,000/
  end

  test "shared links have a title, a text and a picture", %{conn: conn} do
    page = home(conn)

    assert attribute(page, ~s(link[rel="canonical"]), "href") == [url(~p"/")]
    assert [_title] = attribute(page, ~s(meta[property="og:title"]), "content")
    assert [image] = attribute(page, ~s(meta[property="og:image"]), "content")
    assert File.exists?("priv/static" <> URI.parse(image).path)
  end

  test "does not lead to our own news site, nor name it", %{conn: conn} do
    html = conn |> get(~p"/") |> html_response(200)

    refute html =~ ~r/www\.rnews1|rnews1/i
  end

  describe "analytics" do
    defp ssa(page), do: LazyHTML.query(page, ~s(script[src*="seriouslysimpleanalytics.com"]))

    test "counts visits without recording what is typed into forms", %{conn: conn} do
      for path <- [~p"/", ~p"/users/register", ~p"/users/log-in"] do
        script = conn |> get(path) |> html_response(200) |> LazyHTML.from_document() |> ssa()

        assert LazyHTML.attribute(script, "data-site") == ["acct_dashboard1"], path
        assert LazyHTML.attribute(script, "data-forms") == ["false"], path
      end
    end

    test "is not given an address that signs someone in", %{conn: conn} do
      user = user_fixture()

      token =
        extract_user_token(&RNews.Accounts.deliver_login_instructions(user, &1))

      page =
        conn |> get(~p"/users/log-in/#{token}") |> html_response(200) |> LazyHTML.from_document()

      assert page |> ssa() |> Enum.count() == 0
      assert attribute(page, ~s(meta[name="referrer"]), "content") == ["origin"]
    end
  end

  test "signed in, the buttons lead to the dashboard and billing", %{conn: conn} do
    page = conn |> log_in_user(user_fixture()) |> home()

    assert count(page, ~s(main a[href="/users/register"])) == 0
    assert count(page, ~s(main > section:first-child a[href="/dashboard"])) == 1
    assert count(page, ~s(#plan-standard a[href="/billing"])) == 1
  end
end
