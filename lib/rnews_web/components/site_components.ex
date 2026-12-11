defmodule RNewsWeb.SiteComponents do
  @moduledoc "Building blocks shared by the public news site templates."
  use Phoenix.Component
  use Gettext, backend: RNewsWeb.Gettext

  alias RNews.Sites.Category
  alias RNewsWeb.Site.Paths

  @doc "A publication time, rendered in the reader's language by a small script."
  attr :at, DateTime, required: true
  attr :locale, :string, required: true
  attr :format, :string, default: "date", values: ~w(date datetime)
  attr :class, :string, default: nil

  def published_at(assigns) do
    ~H"""
    <time
      datetime={DateTime.to_iso8601(@at)}
      data-local={@format}
      data-lang={RNews.Locales.html_lang(@locale)}
      class={@class}
    >
      {Calendar.strftime(@at, "%Y-%m-%d")}
    </time>
    """
  end

  @doc """
  The small uppercase section label above a headline. `keyword` is a search
  phrase to show instead of the section's name (see
  `RNews.Sites.headline_keyword/3`).
  """
  attr :category, Category, required: true
  attr :locale, :string, required: true
  attr :keyword, :string, default: nil

  def kicker(assigns) do
    ~H"""
    <a
      href={Paths.category_path(@locale, @category.slug)}
      class="text-xs font-semibold uppercase tracking-wider text-(--site-accent) hover:underline rtl:tracking-normal"
    >
      {@keyword || Category.localized_name(@category, @locale)}
    </a>
    """
  end

  @doc "An arrow along the reading direction, so it points left in right-to-left languages."
  attr :to, :string, default: "end", values: ~w(start end)

  def arrow(assigns) do
    ~H"""
    <span aria-hidden="true" class="inline-block rtl:-scale-x-100">
      {if @to == "end", do: "→", else: "←"}
    </span>
    """
  end

  @doc "A headline card used in grids and lists."
  attr :article, :map, required: true
  attr :locale, :string, required: true
  attr :size, :string, default: "md", values: ~w(sm md)
  attr :show_kicker, :boolean, default: true

  def article_card(assigns) do
    ~H"""
    <article
      class="group flex flex-col gap-2"
      lang={RNews.Locales.html_lang(@article.locale)}
      dir={RNews.Locales.dir(@article.locale)}
    >
      <.kicker :if={@show_kicker} category={@article.category} locale={@locale} />
      <h3 class={[
        "font-serif font-bold leading-snug text-zinc-900",
        @size == "md" && "text-xl",
        @size == "sm" && "text-base"
      ]}>
        <a
          href={Paths.article_path(@locale, @article)}
          class="group-hover:underline decoration-2"
        >
          {@article.title}
        </a>
      </h3>
      <p :if={@size == "md"} class="text-sm leading-relaxed text-zinc-600 line-clamp-3">
        {@article.summary}
      </p>
      <.published_at at={@article.published_at} locale={@locale} class="text-xs text-zinc-500" />
    </article>
    """
  end
end
