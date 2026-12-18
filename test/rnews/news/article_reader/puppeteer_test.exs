defmodule RNews.News.ArticleReader.PuppeteerTest do
  # Drives real headless Chrome against local files: no network, but it needs
  # Node and `mix crawler.setup`. Excluded by default; run it with
  #
  #     mix test --only crawler
  use ExUnit.Case, async: true

  @moduletag :crawler
  @moduletag timeout: 180_000

  alias RNews.News.ArticleReader.Puppeteer

  @pages Path.expand("../../../support/fixtures/pages", __DIR__)

  defp url(name), do: "file://" <> Path.join(@pages, name)

  test "skips a teaser and extracts a full article, including text rendered by JavaScript" do
    assert {:ok, page} = Puppeteer.read([url("teaser.html"), url("article.html")])

    assert page.index == 1
    # The canonical link names another host, so the page's own URL is kept.
    assert page.url == url("article.html")
    assert page.title == "Ohio startup opens 40 EV charging stations"
    assert page.site_name == "Example Times"
    assert page.text =~ "Voltway, a Columbus startup founded in 2023"
    assert page.text =~ "reserve a charger up to 30 minutes ahead"
    assert length(String.split(page.text, "\n\n")) >= 6
    refute page.text =~ "Subscribe today"
    refute page.text =~ "All rights reserved"
  end

  test "passes over a page marked as for subscribers, although its text is there" do
    assert {:ok, %{index: 1}} = Puppeteer.read([url("subscribers.html"), url("article.html")])

    assert {:reject, message} = Puppeteer.read([url("subscribers.html")])
    assert message =~ "behind a paywall"
  end

  test "reports why every page failed" do
    assert {:reject, message} = Puppeteer.read([url("teaser.html"), url("missing.html")])
    assert message =~ "could not read any outlet"
    assert message =~ "words of article text"
  end
end
