defmodule RNews.News.Generator do
  @moduledoc """
  Writes one new article for a category:

    1. download the Google News RSS search for the category's keywords over
       its lookback window
    2. cluster the results into stories, skip the ones the site covered or the
       category turned down in the last week and the outlets behind a paywall
       (`RNews.News.Paywall`), and order the top 10 on-topic stories least
       engaging first (`RNews.News.Engagement`)
    3. load the story's article in headless Chrome and extract its readable
       text (`RNews.News.ArticleReader`), trying each outlet that ran it
    4. have Claude extract the facts, after checking the page is a complete
       news report that fits the category's description and has something new
       if the site already ran the story (falling back to the next story if
       not, up to 5 stories; if all are turned down the run is skipped rather
       than retried)
    5. write a new article from the facts alone, as long as they allow
    6. save it, which queues the translations

  `run_for_day/2` does the same with the news of a past day.
  """

  require Logger

  alias RNews.News
  alias RNews.News.{ArticleReader, Engagement, GoogleNews, Paywall, Repeats, Writer}
  alias RNews.News.Engagement.Story
  alias RNews.News.GoogleNews.Item
  alias RNews.Repo
  alias RNews.Sites.Category

  @stories_to_try 5
  @outlets_per_story 5

  @doc """
  Returns `{:ok, article}`, `{:skip, reason}` when there is nothing new to
  write about, or `{:error, reason}`.
  """
  def run(%Category{} = category, now \\ DateTime.utc_now(:second)) do
    with {:ok, items} <- GoogleNews.fetch(category, now) do
      write(items, category, category.lookback_hours, now, fn _item -> now end)
    end
  end

  @doc """
  Like `run/2`, for news published on `day`, a past date. The new article
  gets the date and time of the news story it is based on.
  """
  def run_for_day(%Category{} = category, %Date{} = day) do
    with {:ok, items} <- GoogleNews.fetch_day(category, day) do
      midnight = day |> Date.add(1) |> DateTime.new!(~T[00:00:00])
      write(items, category, 24, midnight, & &1.published_at)
    end
  end

  defp write(items, category, hours, now, published_at) do
    category = Repo.preload(category, :site)

    with {:ok, stories} <- candidates(items, category, hours, now),
         {:ok, story, item, facts} <- research(stories, category, published_at),
         {:ok, draft} <- Writer.write_article(facts, category, category.site) do
      News.create_article(category, %{
        title: draft.title,
        summary: draft.summary,
        body: draft.body,
        facts: facts.facts ++ Enum.map(facts.quotes, &~s(#{&1.speaker}: "#{&1.quote}")),
        source_url: facts.source_url,
        source_title: facts.source_title,
        source_name: facts.publisher,
        source_published_at: item.published_at,
        google_news_id: Story.lead(story).id,
        coverage_count: story.coverage,
        engagement_score: story.score,
        published_at: published_at.(item)
      })
    end
  end

  defp candidates([], _category, _hours, _now),
    do: {:skip, "Google News had no stories in the window"}

  defp candidates(items, category, hours, now) do
    covered = News.recent_sources(category, now)

    skip_ids =
      category
      |> News.rejected_ids()
      |> MapSet.union(MapSet.new(covered, & &1.google_news_id))
      |> MapSet.union(News.covered_ids(category, Enum.map(items, & &1.id)))

    fresh =
      items
      |> Engagement.stories(hours, now)
      |> Enum.reject(fn story ->
        Enum.any?(story.items, fn item ->
          MapSet.member?(skip_ids, item.id) or
            Enum.any?(
              covered,
              &(Engagement.same_story?(&1.source_title, item.title) or
                  Engagement.same_story?(&1.title, item.title))
            )
        end)
      end)

    free = Enum.flat_map(fresh, &without_paywalls/1)

    case {fresh, free, Engagement.least_engaging(free, category.keywords)} do
      {[], _, _} -> {:skip, "every story in the window has been covered or turned down"}
      {_, [], _} -> {:skip, "every new story in the window is behind a paywall"}
      {_, _, []} -> {:skip, "no new headline in the window mentions the category's keywords"}
      {_, _, stories} -> {:ok, stories}
    end
  end

  # The story with only the outlets that can be read without a subscription, if any.
  defp without_paywalls(story) do
    case Enum.reject(story.items, &(&1 |> Item.domain() |> Paywall.site?())) do
      [] -> []
      items -> [%{story | items: items}]
    end
  end

  # Stories turned down for their content are skipped. An API or crawler
  # failure stops the run so the job retries later.
  defp research(stories, category, published_at) do
    tried = Enum.take(stories, @stories_to_try)

    tried
    |> Enum.reduce_while([], fn story, rejections ->
      case read_story(story, category, published_at) do
        {:ok, item, facts} ->
          {:halt, {:ok, story, item, facts}}

        {:reject, reason} ->
          News.record_rejection(category, story.items, reason)

          Logger.warning(
            "Skipping story #{inspect(Story.lead(story).title)} for category #{category.id}: #{reason}"
          )

          {:cont, [reason | rejections]}

        {:error, _reason} = error ->
          {:halt, error}
      end
    end)
    |> case do
      [last | _] ->
        {:skip, "none of the #{length(tried)} stories tried could be used (last: #{last})"}

      result ->
        result
    end
  end

  # One outlet per website, in Google's order.
  defp read_story(%Story{items: items}, category, published_at) do
    outlets =
      items
      |> Enum.filter(& &1.link)
      |> Enum.uniq_by(&(Item.domain(&1) || &1.publisher))
      |> Enum.take(@outlets_per_story)

    with {:ok, page} <- ArticleReader.read(Enum.map(outlets, & &1.link)),
         item = Enum.at(outlets, page.index),
         earlier = Repeats.earlier(category.site_id, page, published_at.(item)),
         {:ok, facts} <- Writer.extract_facts(page, item, category, earlier) do
      {:ok, item, facts}
    end
  end
end
