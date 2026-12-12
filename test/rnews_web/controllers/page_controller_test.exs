defmodule RNewsWeb.PageControllerTest do
  use RNewsWeb.ConnCase

  import RNews.AccountsFixtures

  alias RNews.Sites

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
      assert count(page, ~s(#steps a[href^="https://www.rnews1.com/#{locale}/"])) == 1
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

  test "shows the newest stories of our own news site, where there is one", %{conn: conn} do
    assert conn |> home() |> count("#example") == 0

    site = site_fixture(user_scope_fixture())
    # "www" is reserved, so only we can have it.
    site = site |> Ecto.Changeset.change(slug: "www") |> RNews.Repo.update!()
    sports = category_fixture(site, %{name: "Sports"})
    # A section without stories, and one the page does not show.
    category_fixture(site, %{name: "Technology", interval_hours: 48})
    other = category_fixture(site, %{name: "Electric Vehicles", interval_hours: 48})

    hour_ago = DateTime.add(DateTime.utc_now(:second), -1, :hour)
    article_fixture(sports, %{title: "The older story", published_at: hour_ago})
    newest = article_fixture(sports, %{title: "The newest story"})
    article_fixture(other, %{title: "Another section's story"})

    page = home(conn)
    assert [link] = attribute(page, "#example li a", "href")
    assert String.starts_with?(link, Sites.public_url(site) <> "/en/sports/" <> newest.slug)
    assert page |> LazyHTML.query("#example li") |> LazyHTML.text() =~ "The newest story"
    assert [image] = attribute(page, "#example li img", "src")
    assert image =~ "/images/heroes/sports-"
  end

  test "signed in, the buttons lead to the dashboard and billing", %{conn: conn} do
    page = conn |> log_in_user(user_fixture()) |> home()

    assert count(page, ~s(main a[href="/users/register"])) == 0
    assert count(page, ~s(main > section:first-child a[href="/dashboard"])) == 1
    assert count(page, ~s(#plan-standard a[href="/billing"])) == 1
  end
end
