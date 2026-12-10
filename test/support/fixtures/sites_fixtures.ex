defmodule RNews.SitesFixtures do
  @moduledoc "Test helpers for sites, categories, articles and the stubbed outside world."

  alias RNews.{News, Repo, Sites}

  def site_fixture(scope, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        name: "The Daily Circuit",
        slug: "circuit#{System.unique_integer([:positive])}",
        tagline: "Technology news, every day"
      })

    {:ok, site} = Sites.create_site(scope, attrs)
    site
  end

  def category_fixture(site, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        name: "Electric Vehicles",
        keywords_text: "electric vehicles, EV charging"
      })

    {:ok, category} = Sites.create_category(site, attrs)
    category
  end

  def article_fixture(category, attrs \\ %{}) do
    n = System.unique_integer([:positive])

    attrs =
      Enum.into(attrs, %{
        title: "Charging network #{n} doubles in size",
        summary: "A short summary #{n}.",
        body: "First paragraph #{n}.\n\nSecond paragraph.",
        facts: ["Fact one.", "Fact two."],
        source_url: "https://example.org/story-#{n}",
        source_title: "Source headline #{n}",
        source_name: "Example News",
        google_news_id: "gn-#{n}",
        published_at: DateTime.utc_now(:second)
      })

    {:ok, article} = News.create_article(category, attrs)
    article
  end

  def translation_fixture(article, locale, attrs \\ %{}) do
    attrs =
      Enum.into(attrs, %{
        title: "Título #{article.id}",
        summary: "Resumen.",
        body: "Primer párrafo.\n\nSegundo párrafo."
      })

    {:ok, translation} = News.put_translation(article, locale, attrs)
    translation
  end

  @doc "A conn whose host is the site's subdomain, so requests reach its news site."
  def site_conn(site), do: %{Phoenix.ConnTest.build_conn() | host: Sites.subdomain_host(site)}

  ## Google News

  @doc "An RSS document shaped like Google News search results."
  def google_news_rss(items) do
    rendered =
      Enum.map_join(items, "\n", fn item ->
        """
        <item><title>#{escape(item.title)} - #{escape(item.publisher)}</title>\
        <link>#{google_news_link(item.id)}</link>\
        <guid isPermaLink="false">#{item.id}</guid>\
        <pubDate>#{Calendar.strftime(item.published_at, "%a, %d %b %Y %H:%M:%S GMT")}</pubDate>\
        <description>&lt;a href="https://news.google.com/rss/articles/#{item.id}"&gt;#{escape(item.title)}&lt;/a&gt;</description>\
        <source url="#{item.publisher_url}">#{escape(item.publisher)}</source></item>
        """
      end)

    """
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?><rss version="2.0" xmlns:media="http://search.yahoo.com/mrss/"><channel><generator>NFE/5.0</generator><title>Google News</title><link>https://news.google.com/</link><language>en-US</language><description>Google News</description>
    #{rendered}
    </channel></rss>
    """
  end

  def stub_google_news(items) do
    xml = google_news_rss(items)

    Req.Test.stub(RNews.News.GoogleNews, fn conn ->
      conn
      |> Plug.Conn.put_resp_content_type("application/rss+xml")
      |> Plug.Conn.send_resp(200, xml)
    end)
  end

  ## Claude

  @doc """
  Stubs the Claude API. `responder` gets the decoded request body and returns
  the response body (a map) or `{status, body}`.
  """
  def stub_claude(responder) do
    Req.Test.stub(RNews.LLM, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      request = Jason.decode!(raw)

      case responder.(request) do
        {status, body} -> conn |> Plug.Conn.put_status(status) |> Req.Test.json(body)
        body -> Req.Test.json(conn, body)
      end
    end)
  end

  def claude_text(map) do
    %{
      "model" => "claude-haiku-5-5",
      "stop_reason" => "end_turn",
      "content" => [
        %{"type" => "thinking", "thinking" => ""},
        %{"type" => "text", "text" => Jason.encode!(map)}
      ],
      "usage" => %{"input_tokens" => 10, "output_tokens" => 10}
    }
  end

  @doc "A Claude stub that plays every role in the article pipeline."
  def stub_claude_pipeline(opts \\ []) do
    facts = Keyword.get(opts, :facts, Enum.map(1..8, &"Fact number #{&1} about the story."))

    stub_claude(fn request ->
      system = request["system"]

      cond do
        system =~ "research desk" ->
          claude_text(facts_result(facts))

        system =~ "staff reporter" ->
          claude_text(%{
            "title" => "Stellantis cuts EV charging prices by up to 25%",
            "summary" => "EV owners save at IONNA stations.",
            "paragraphs" => ["Paragraph one about the news.", "Paragraph two with context."]
          })

        system =~ "news translator" ->
          claude_text(%{
            "title" => "Titre traduit",
            "summary" => "Résumé traduit.",
            "paragraphs" => ["Paragraphe un.", "Paragraphe deux."]
          })

        system =~ "section" ->
          claude_text(Map.new(RNews.Locales.translations(), &{&1, "Name-#{&1}"}))
      end
    end)
  end

  @doc "What the fact-extraction call returns for a usable article."
  def facts_result(facts \\ Enum.map(1..8, &"Fact number #{&1} about the story.")) do
    %{
      "is_news_article" => true,
      "on_topic" => true,
      "note" => nil,
      "facts" => facts,
      "quotes" => [%{"speaker" => "Jane Doe, CEO", "quote" => "Charging should be easy."}]
    }
  end

  ## Article pages

  @doc "The Google News link that `google_news_rss/1` gives an item."
  def google_news_link(id), do: "https://news.google.com/rss/articles/#{id}?oc=5"

  @doc """
  Serves article pages to the generator without a browser. `pages` is passed
  to `RNews.FakeArticleReader.put/1`; by default every link reads as a full
  article.
  """
  def stub_article_reader(
        pages \\ fn _url -> %{title: "Original headline", text: "Article text."} end
      ) do
    RNews.FakeArticleReader.put(pages)
  end

  defp escape(text), do: text |> Phoenix.HTML.html_escape() |> Phoenix.HTML.safe_to_string()

  def reload(struct), do: Repo.reload!(struct)
end
