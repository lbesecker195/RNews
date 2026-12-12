defmodule RNewsWeb.Site.HindiHostTest do
  use RNewsWeb.ConnCase, async: true

  import RNews.AccountsFixtures

  alias RNews.{Repo, Sites}

  @hindi RNews.Sites.base_url("www.localhost") <> "/hi"

  setup do
    scope = user_scope_fixture()
    site = site_fixture(scope, %{translation_locales: ["hi", "es"]})
    # "www" is reserved, so only we can have it.
    site = site |> Ecto.Changeset.change(slug: "www") |> Repo.update!()

    for name <- ["Business", "Entertainment", "Technology", "International", "Sports"],
        do: category_fixture(site, %{name: name, interval_hours: 48})

    [sports] = for c <- Sites.list_public_categories(site), c.slug == "sports", do: c
    Sites.put_category_translations(sports, %{"hi" => "खेल"})

    %{scope: scope, site: site}
  end

  defp request(conn, path, host \\ "hindi.localhost"), do: get(%{conn | host: host}, path)

  defp search(words), do: "/search?" <> URI.encode_query(%{"q" => words})

  test "the old front page leads to the Hindi front page", %{conn: conn} do
    for path <- [
          "/",
          "/?m=1",
          "/author/admin/",
          "/2017/02/Ajmer34.html",
          "/search/label/Interview"
        ] do
      assert conn |> request(path) |> redirected_to(301) == @hindi, path
    end

    assert conn |> request("/", "www.hindi.localhost") |> redirected_to(301) == @hindi
    assert conn |> request("/", "HINDI.localhost") |> redirected_to(301) == @hindi
  end

  test "an address or a search about a category leads to it in Hindi", %{conn: conn} do
    for {path, category} <- [
          {"/search/label/Business", "business"},
          {"/search/label/TV", "entertainment"},
          {"/search/label/India", "international"},
          {"/search/label/" <> URI.encode("खेल"), "sports"},
          {"/2018/02/complete-budget-speech-2018-of-vasundhara-raje.html", "business"},
          {"/2018/02/holani-consultants-now-also-enters-in-merchant-banking-sector.html",
           "business"},
          {"/2017/08/smartphone-will-be-ban-in-government-office-now.html", "technology"},
          {"/p/pr-newswire.html?rkey=2017&filter=7548", "business"},
          {"/vod/show/area/" <> URI.encode("日本") <> "/id/53/year/2002.html", "entertainment"},
          {search("नोटबंदी"), "business"},
          {search("बाहुबली 2 : द कन्क्लूजन"), "entertainment"},
          # With and without the dot below.
          {search("नई फ़िल्म"), "entertainment"},
          {search("नई फिल्म"), "entertainment"}
        ] do
      assert conn |> request(path) |> redirected_to(301) == "#{@hindi}/category/#{category}", path
    end
  end

  test "a category the site does not have is no guess", %{conn: conn} do
    assert conn |> request("/search/label/Yoga") |> redirected_to(301) == @hindi
  end

  test "files and the API are 404s", %{conn: conn} do
    for path <- ["/wp-includes/css/buttons.css", "/api/v1/auto_login", "/.env", "/robots.txt"] do
      assert conn |> request(path) |> response(404) == "Not found", path
    end
  end

  test "an address that is not valid still leads somewhere", %{conn: conn} do
    for path <- ["/%zz", "/%ff%fe"] do
      assert conn |> request(path) |> redirected_to(301) == @hindi, path
    end
  end

  test "without a Hindi edition the host is like any that has no site", context do
    %{conn: conn, scope: scope, site: site} = context
    {:ok, _site} = Sites.update_site(scope, site, %{translation_locales: ["es"]})

    assert conn |> request("/") |> html_response(200) =~ "app.js"
  end
end
