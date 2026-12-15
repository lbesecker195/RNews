defmodule RNewsWeb.GuideLiveTest do
  use RNewsWeb.ConnCase, async: true

  import Phoenix.LiveViewTest

  alias RNews.Repo
  alias RNews.News.{Tag, TagGuide, Tags}

  @body """
  The first paragraph, with **bold** words.

  ## A heading

  - One
  - Two
  """

  # The editor's document for `@body`, as the hook sends it.
  defp doc(extra \\ []) do
    text = fn text, marks -> %{"type" => "text", "text" => text, "marks" => marks} end
    paragraph = fn content -> %{"type" => "paragraph", "content" => content} end
    item = fn words -> %{"type" => "listItem", "content" => [paragraph.([text.(words, [])])]} end

    Jason.encode!(%{
      "type" => "doc",
      "content" =>
        [
          paragraph.([
            text.("The first paragraph, with ", []),
            text.("bold", [%{"type" => "bold"}]),
            text.(" words.", [])
          ]),
          %{
            "type" => "heading",
            "attrs" => %{"level" => 2},
            "content" => [text.("A heading", [])]
          },
          %{"type" => "bulletList", "content" => [item.("One"), item.("Two")]}
        ] ++ extra
    })
  end

  # Hidden fields, as the editor's is, take their value apart from the form's.
  defp submit(lv, fields, body_json) do
    lv |> form("#guide-form", guide: fields) |> render_submit(%{guide: %{body_json: body_json}})
  end

  defp guide(attrs \\ %{}) do
    Map.merge(
      %{
        name: "Web Analytics",
        keywords: ["web analytics tools", "GA4 alternative"],
        title: "Web Analytics Tools Compared",
        summary: "Which one to use.",
        body: String.trim(@body)
      },
      attrs
    )
  end

  test "the guides need a login", %{conn: conn} do
    assert {:error, {:redirect, %{to: "/users/log-in"}}} = live(conn, ~p"/sites/1/guides")
  end

  describe "signed in" do
    setup :register_and_log_in_user

    setup %{scope: scope} do
      %{site: site_fixture(scope, %{translation_locales: ["es"]})}
    end

    test "only the owner sees a site's guides", %{conn: conn} do
      other = site_fixture(RNews.Accounts.Scope.for_user(RNews.AccountsFixtures.user_fixture()))
      assert_raise Ecto.NoResultsError, fn -> live(conn, ~p"/sites/#{other}/guides") end
    end

    test "writes a guide, which is live at once", %{conn: conn, site: site} do
      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/guides")
      assert has_element?(lv, "#guides-empty")

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/guides/new")
      assert has_element?(lv, "#guide-editor[phx-hook=GuideEditor][phx-update=ignore]")

      lv |> form("#guide-form", guide: %{keyword: "web analytics tools"}) |> render_change()
      assert element(lv, "#address-preview") |> render() =~ "/web-analytics-tools"

      params = %{
        name: "Web Analytics",
        keyword: "web analytics tools",
        phrases: "GA4 alternative\nweb analytics tools\n",
        title: "Web Analytics Tools Compared",
        summary: "Which one to use."
      }

      {:ok, lv, html} = lv |> submit(params, doc()) |> follow_redirect(conn)

      assert html =~ "is live at /web-analytics-tools"
      tag = Tags.get_tag(site, "web-analytics-tools")
      assert %Tag{pinned: true, name: "Web Analytics"} = tag
      assert Tags.get_guide(tag.id, "en").body == String.trim(@body)
      assert has_element?(lv, "#guide-#{tag.id}", "Web Analytics Tools Compared")

      assert Repo.get_by!(RNews.News.TagKeywords, tag_id: tag.id, locale: "en").phrases ==
               ["Web Analytics Tools", "GA4 Alternative"]
    end

    test "says what is missing", %{conn: conn, site: site} do
      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/guides/new")
      empty = Jason.encode!(%{"type" => "doc", "content" => [%{"type" => "paragraph"}]})

      submit(lv, %{name: "Web Analytics", keyword: "web analytics"}, empty)

      assert has_element?(lv, "#guide-form", "can't be blank")
      assert has_element?(lv, "#body-error")
      assert Repo.aggregate(Tag, :count) == 0
    end

    test "an address another page has is refused", %{conn: conn, site: site} do
      {:ok, _} = Tags.pin(site, guide(%{name: "Analytics", keywords: ["web analytics"]}))
      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/guides/new")

      lv |> form("#guide-form", guide: %{keyword: "Web Analytics"}) |> render_change()
      assert element(lv, "#address-preview") |> render() =~ "Another page has this address"

      submit(lv, %{name: "Other", keyword: "web analytics", title: "T", summary: "S"}, doc())

      assert has_element?(lv, "#guide-form", "another page has this address")
      assert Tags.get_tag(site, "other") == nil
    end

    test "edits a guide; its translations stay until the text changes", %{conn: conn, site: site} do
      {:ok, tag} = Tags.pin(site, guide())
      Tags.put_guide(tag.id, "es", %{title: "Herramientas", summary: "Cuál.", body: "Elige."})

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/guides/#{tag.id}/edit")
      assert has_element?(lv, ~s(#guide_title[value="Web Analytics Tools Compared"]))
      assert has_element?(lv, ~s(#guide_keyword[value="web analytics tools"]))
      assert element(lv, "#guide_phrases") |> render() =~ "GA4 Alternative"
      assert has_element?(lv, "#view-page[href$='/web-analytics-tools']")
      assert element(lv, "#guide-editor") |> render() =~ "&lt;strong&gt;bold&lt;/strong&gt;"

      # New phrases, the same text: the editor sends nothing when it has not run.
      lv
      |> form("#guide-form", guide: %{phrases: "GA4 alternative\nanalytics without cookies"})
      |> render_submit()

      assert Tags.get_guide(tag.id, "es").title == "Herramientas"

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/guides/#{tag.id}/edit")
      more = [%{"type" => "paragraph", "content" => [%{"type" => "text", "text" => "More."}]}]
      submit(lv, %{}, doc(more))

      assert Tags.get_guide(tag.id, "en").body == String.trim(@body) <> "\n\nMore."
      assert Tags.get_guide(tag.id, "es") == nil
      assert Tags.get_tag(site, "web-analytics-tools").id == tag.id
    end

    test "imports a Markdown file into the form and the editor", %{conn: conn, site: site} do
      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/guides/new")

      text = """
      ---
      tag: Heatmaps
      title: "Privacy-Friendly Heatmaps"
      meta_description: "Heatmaps without cookies."
      target_keywords:
        - privacy friendly heatmap
        - free website heatmap
      ---

      # Privacy-Friendly Heatmaps

      Where people **click**.
      """

      lv
      |> file_input("#import-form", :markdown, [
        %{name: "heatmaps.md", content: text, type: "text/markdown"}
      ])
      |> render_upload("heatmaps.md")

      assert has_element?(lv, ~s(#guide_name[value="Heatmaps"]))
      assert has_element?(lv, ~s(#guide_title[value="Privacy-Friendly Heatmaps"]))
      assert has_element?(lv, ~s(#guide_keyword[value="privacy friendly heatmap"]))
      assert element(lv, "#guide_phrases") |> render() =~ "free website heatmap"

      assert_push_event(lv, "guide-editor:set", %{
        html: "<p>Where people <strong>click</strong>.</p>"
      })

      # Saved as it is, without the editor having run.
      {:ok, _lv, _html} = lv |> form("#guide-form") |> render_submit() |> follow_redirect(conn)
      tag = Tags.get_tag(site, "privacy-friendly-heatmap")
      assert Tags.get_guide(tag.id, "en").body == "Where people **click**."
    end

    test "removes a guide in every language", %{conn: conn, site: site} do
      {:ok, tag} = Tags.pin(site, guide())
      Tags.put_guide(tag.id, "es", %{title: "Herramientas", summary: "Cuál.", body: "Elige."})

      {:ok, lv, _html} = live(conn, ~p"/sites/#{site}/guides/#{tag.id}/edit")
      {:ok, lv, _html} = lv |> element("#remove-guide") |> render_click() |> follow_redirect(conn)

      assert has_element?(lv, "#guides-empty")
      refute Repo.get!(Tag, tag.id).pinned
      assert Repo.aggregate(TagGuide, :count) == 0
    end
  end
end
