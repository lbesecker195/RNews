defmodule RNewsWeb.PageController do
  use RNewsWeb, :controller

  alias RNews.{Locales, News, Sites}
  alias RNewsWeb.Site.{HeroImage, Paths}

  # The sections of our own news site whose newest story the home page shows.
  @sections ~w(cosmic technology entertainment sports)

  def home(conn, _params) do
    render(conn, :home,
      page_title: "AI news site that writes itself, on your domain",
      page_description:
        "Choose your topics. RNews finds the stories, writes original articles from the facts, translates them and publishes them on your own domain.",
      canonical_url: url(~p"/"),
      share_image: url(~p"/images/share.jpg"),
      stories: stories()
    )
  end

  def robots(conn, _params), do: text(conn, "User-agent: *\nAllow: /\n")

  # None where there is no such site, as on a developer's computer.
  defp stories do
    case Sites.site_for_slug("www") do
      nil -> []
      site -> Enum.flat_map(@sections, &newest(site, &1))
    end
  end

  defp newest(site, slug) do
    with %{} = category <- Sites.get_public_category(site, slug),
         [article] <- News.list_recent(site, category: category, limit: 1),
         path = Paths.article_path(Locales.source(), article),
         %{small: image} <- HeroImage.for_path(category, path) do
      [
        %{
          section: category.name,
          title: article.title,
          url: Sites.public_url(site) <> path,
          image: image
        }
      ]
    else
      _ -> []
    end
  end
end
