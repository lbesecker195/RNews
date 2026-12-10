defmodule RNews.News.EngagementTest do
  use ExUnit.Case, async: true

  alias RNews.News.Engagement
  alias RNews.News.Engagement.Story
  alias RNews.News.GoogleNews.Item

  @now ~U[2026-12-09 12:00:00Z]

  defp item(rank, title, domain, hours_ago \\ 1) do
    %Item{
      id: "id-#{rank}",
      rank: rank,
      title: title,
      publisher: domain,
      publisher_url: "https://#{domain}",
      published_at: DateTime.add(@now, -hours_ago, :hour)
    }
  end

  test "clusters headlines into stories and scores coverage highest" do
    items = [
      item(0, "Local council approves new bike lanes downtown", "localpaper.com"),
      item(1, "Stellantis offers 25% off EV charging at IONNA stations", "electrek.co"),
      item(2, "Stellantis gives EV owners up to 25% off IONNA charging", "insideevs.com"),
      item(3, "IONNA charging discount: Stellantis owners save 25%", "theverge.com"),
      item(4, "Weather turns cold across the region", "weather.com")
    ]

    [council, ionna, weather] = Engagement.stories(items, 24, @now)

    assert Story.lead(council).id == "id-0"
    assert ionna.coverage == 3
    assert length(ionna.items) == 3
    assert ionna.score > council.score
    assert council.score > weather.score
  end

  test "the same outlet twice counts as one" do
    items = [
      item(0, "Tesla recalls Cybertruck over pedal issue", "a.com"),
      item(1, "Tesla Cybertruck recall over accelerator pedal", "a.com")
    ]

    assert [%{coverage: 1, items: [_, _]}] = Engagement.stories(items, 24, @now)
  end

  test "least_engaging/3 orders the top on-topic stories, least engaging first" do
    items = [
      item(0, "CEO of Acme steps down after five years", "a.com"),
      item(1, "Acme CEO steps down after five years at the helm", "b.com"),
      item(2, "Markets close higher on Friday", "c.com"),
      item(3, "Startup CEOs rethink remote work", "d.com"),
      item(4, "Chip maker names new CEO", "e.com")
    ]

    stories = Engagement.stories(items, 24, @now)
    picks = Engagement.least_engaging(stories, ["CEO"])

    # "Markets close higher" never mentions a CEO; the Acme story has two outlets.
    assert Enum.map(picks, &Story.lead(&1).id) == ["id-4", "id-3", "id-0"]

    assert [%Story{} = only] = Engagement.least_engaging(stories, ["CEO"], 1)
    assert Story.lead(only).id == "id-0"
  end

  test "on_topic?/2 needs every word of a keyword in a headline, plurals included" do
    story = %Story{items: [item(0, "EVs get cheaper to charge in Ohio", "a.com")]}

    assert Engagement.on_topic?(story, ["EV"])
    assert Engagement.on_topic?(story, ["solar", "ev"])
    refute Engagement.on_topic?(story, ["electric vehicles"])
    refute Engagement.on_topic?(story, ["  "])
  end

  test "same_story?/2 matches rewordings but not unrelated headlines" do
    assert Engagement.same_story?(
             "Stellantis offers 25% off EV charging at IONNA stations",
             "Stellantis EV owners get 25% off IONNA charging"
           )

    refute Engagement.same_story?(
             "Stellantis offers EV charging discount",
             "Ford cuts F-150 Lightning output"
           )

    refute Engagement.same_story?(nil, "anything")
  end
end
