defmodule RNews.News.Repeats do
  @moduledoc """
  Finds the articles a site already has about a story it is about to cover, in
  any section, so that Claude can tell whether there is anything new to say
  (`RNews.News.Writer.extract_facts/4`). It compares the words of the texts, as
  `RNews.News.Links` does, and costs nothing.
  """

  import Ecto.Query, warn: false

  alias RNews.News.{Article, Links}
  alias RNews.Repo

  @days 30
  @at_most 3
  # Two articles about one event score 0.3 or more on a large site, and less on
  # a small one. Claude decides, so this may also let through some that are
  # about something else.
  @min_score 0.12

  @doc """
  Up to three of the site's articles from within a month of `time` that are
  most like `page`, the text read from a news site, best first.
  """
  def earlier(site_id, page, time) do
    articles =
      Repo.all(
        from a in Article,
          where: a.site_id == ^site_id,
          where: a.published_at >= ^DateTime.add(time, -@days, :day),
          where: a.published_at <= ^DateTime.add(time, @days, :day),
          select: map(a, [:id, :title, :summary, :body, :published_at])
      )

    by_id = Map.new(articles, &{&1.id, &1})

    %{id: 0, title: page.title || "", summary: "", body: page.text}
    |> Links.related(articles)
    |> Enum.filter(fn {_id, score} -> score >= @min_score end)
    |> Enum.take(@at_most)
    |> Enum.map(fn {id, _score} -> by_id[id] end)
  end
end
