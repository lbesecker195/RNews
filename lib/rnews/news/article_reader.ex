defmodule RNews.News.ArticleReader do
  @moduledoc """
  Reads the text of a published news article from the web.

  The default reader, `RNews.News.ArticleReader.Puppeteer`, loads pages in
  headless Chrome. Tests use a fake, set with
  `config :rnews, :article_reader, RNews.FakeArticleReader`.
  """

  @typedoc """
  An article read from the web. `index` is the position of the URL it came
  from in the list passed to `read/1`; `url` is where the page ended up.
  """
  @type page :: %{
          index: non_neg_integer(),
          url: String.t(),
          title: String.t() | nil,
          site_name: String.t() | nil,
          byline: String.t() | nil,
          text: String.t(),
          word_count: non_neg_integer()
        }

  @doc """
  Tries `urls` in order and returns the first one with enough readable
  article text.

  `{:reject, reason}` means none of the pages could be used (paywalls,
  blocked bots, no redirect): trying again will not help. `{:error, reason}`
  means the reader itself failed, for example Node.js is missing.
  """
  @callback read(urls :: [String.t()]) ::
              {:ok, page()} | {:reject, String.t()} | {:error, String.t()}

  def read(urls), do: impl().read(urls)

  defp impl, do: Application.get_env(:rnews, :article_reader, RNews.News.ArticleReader.Puppeteer)
end
