defmodule RNewsWeb.ArticleAPI do
  @moduledoc "Parameter handling shared by both article API controllers."

  import Plug.Conn
  import Phoenix.Controller

  alias RNews.{News, Sites}

  @doc """
  Responds with the newest `limit` articles (default 10, max #{News.max_limit()})
  of `category_slug`, in `locale` (default English).
  """
  def respond(conn, site, category_slug, params) do
    with {:ok, locale} <- parse_locale(site, params["locale"] || params["lang"]),
         {:ok, limit} <- parse_limit(params["limit"] || params["n"]),
         {:ok, category} <- fetch_category(site, category_slug) do
      articles = News.list_recent(site, category: category, locale: locale, limit: limit)

      conn
      |> put_view(json: RNewsWeb.ArticleJSON)
      |> render(:articles, site: site, category: category, locale: locale, articles: articles)
    else
      {:error, status, message} -> error(conn, status, message)
    end
  end

  def error(conn, status, message) do
    conn
    |> put_status(status)
    |> put_view(json: RNewsWeb.ArticleJSON)
    |> render(:error, message: message)
  end

  defp parse_locale(site, nil), do: parse_locale(site, RNews.Locales.source())

  defp parse_locale(site, locale) do
    locales = Sites.locales(site)

    if locale in locales,
      do: {:ok, locale},
      else: {:error, :bad_request, "locale must be one of: #{Enum.join(locales, ", ")}"}
  end

  defp parse_limit(nil), do: {:ok, 10}

  defp parse_limit(value) do
    case Integer.parse(to_string(value)) do
      {n, ""} when n >= 1 and n <= 50 -> {:ok, n}
      _ -> {:error, :bad_request, "limit must be a whole number from 1 to #{News.max_limit()}"}
    end
  end

  defp fetch_category(site, slug) do
    case Sites.get_public_category(site, slug) do
      nil -> {:error, :not_found, "no category #{inspect(slug)} on this site"}
      category -> {:ok, category}
    end
  end
end
