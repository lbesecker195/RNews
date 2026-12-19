defmodule RNews.Budget do
  @moduledoc """
  Decides what the Claude credit goes to. New credit comes once a month, on the
  18th, and has to last until the next:

    * The articles of the day and their translations are always written.
    * The names, phrases and guides of new topics (`:new`) need credit beyond
      what the daily articles cost until the 18th.
    * Backfill (`:backfill`) is everything about the past: articles about
      earlier days, and what older articles and topics lack in a language. It
      gets only the credit beyond 1.2 times what all the rest costs until the
      18th. Catching up on a few missed days, which someone starts by hand
      (`RNews.Workers.BackfillArticles.catch_up/3`), does not ask.

  While an article of the day waits to be written, neither of the last two goes.

  Claude has no API for the credit left, so RNews counts. Every call's cost is
  saved (`RNews.Budget.Spending`), and the credit left is the last known balance
  (`RNews.Budget.Balance`) less what was spent since. It becomes known when

    * someone tells (`deploy/credit.sh 60`),
    * a call fails because there is none left, or
    * calls go through on or after the 18th, when `RNEWS_MONTHLY_CREDIT` says
      how much comes.

  If calls go through again after it ran out, someone added credit. Until they
  tell how much, the balance is unknown, and there is no backfill. Only what
  RNews spends is counted, not what other programs on the account do.
  """
  import Ecto.Query, warn: false

  alias RNews.{Billing, Repo}
  alias RNews.Accounts.User
  alias RNews.Budget.{Balance, Spending}
  alias RNews.News.Article
  alias RNews.Sites.{Category, Site}

  # Dollars, measured in December 2026 over 960 articles of 500 words and 370
  # guides. An article's include the stories turned down on the way to it.
  @costs %{
    article: 0.0085,
    translation: 0.0013,
    headline_keywords: 0.01,
    page_keyword: 0.04,
    tag_keywords: 0.0013,
    guide: 0.055,
    guide_translation: 0.0025
  }
  # How many topics become ready for their page with each article.
  @guides_per_article 0.24

  @margin 1.2
  @recent_hours 48

  @doc "What one of these is expected to cost, in dollars."
  def cost(what), do: Map.fetch!(@costs, what)

  ## What may be spent

  @doc "Whether something from this time still counts as news, not as backfill."
  def recent?(%DateTime{} = time),
    do: DateTime.diff(DateTime.utc_now(), time, :hour) < @recent_hours

  @doc "As many of `list` as there is credit for, at `cost` dollars each. `kind` is `:new` or `:backfill`."
  def take([], _kind, _cost), do: []

  def take(list, kind, cost) do
    case room(kind) do
      :unlimited -> list
      room -> Enum.take(list, trunc(room / cost))
    end
  end

  @doc "Whether there is credit for something of this `kind` that costs `cost` dollars."
  def affords?(kind, cost), do: take([:it], kind, cost) != []

  # The dollars that may go to this kind of work.
  defp room(kind) do
    case {article_waiting?(), kind, balance()} do
      {true, _kind, _balance} -> 0
      {false, :new, nil} -> :unlimited
      {false, :backfill, nil} -> 0
      {false, :new, balance} -> max(balance - rest_of_month().articles, 0)
      {false, :backfill, balance} -> max(balance - @margin * rest_of_month().all, 0)
    end
  end

  defp article_waiting? do
    from(j in Oban.Job,
      where: j.worker == "RNews.Workers.GenerateArticle",
      where: j.state in ["available", "scheduled", "executing", "retryable"]
    )
    |> Repo.exists?()
  end

  ## What the rest of the month costs

  @doc """
  What publishing on schedule is expected to cost until new credit comes, in
  dollars: the `articles` with their translations, and `all` with the guides to
  new topics.
  """
  def rest_of_month(now \\ DateTime.utc_now()) do
    days = DateTime.diff(next_credit(now), now) / 86_400
    sections = Enum.map(scheduled(), &per_day/1)

    %{
      articles: days * Enum.sum(for s <- sections, do: s.articles),
      all: days * Enum.sum(for s <- sections, do: s.articles + s.guides)
    }
  end

  @doc "When new credit comes next."
  def next_credit(now \\ DateTime.utc_now()) do
    last = last_credit(now)
    %{last | month: 1 + rem(last.month, 12), year: last.year + div(last.month, 12)}
  end

  defp last_credit(now) do
    day = config(:credit_day, 18)

    month =
      if now.day >= day, do: Date.new!(now.year, now.month, day), else: month_before(now, day)

    DateTime.new!(month, ~T[00:00:00])
  end

  defp month_before(%{year: year, month: 1}, day), do: Date.new!(year - 1, 12, day)
  defp month_before(%{year: year, month: month}, day), do: Date.new!(year, month - 1, day)

  # The sections that publish on their own, as `{section, languages}`.
  defp scheduled do
    from(c in Category,
      join: s in Site,
      on: s.id == c.site_id,
      join: u in User,
      on: u.id == s.user_id,
      where: c.enabled,
      select: {c, s.translation_locales, u}
    )
    |> Repo.all()
    |> Enum.filter(fn {_section, _locales, user} -> Billing.publishing?(user) end)
    |> Enum.map(fn {section, locales, _user} -> {section, length(locales)} end)
  end

  defp per_day({section, languages}) do
    articles = 24 / section.interval_hours
    words = usual_words(section) / 500

    guide =
      cost(:page_keyword) + cost(:guide) + cost(:tag_keywords) +
        languages * (cost(:guide_translation) + cost(:tag_keywords))

    %{
      articles: articles * words * (cost(:article) + languages * cost(:translation)),
      guides: articles * @guides_per_article * guide
    }
  end

  # How long the section's articles are depends on the stories, so this goes by
  # the last ten.
  defp usual_words(section) do
    last =
      from a in Article,
        where: a.category_id == ^section.id,
        order_by: [desc: a.id],
        limit: 10,
        select: a.word_count

    case Repo.all(last) do
      [] -> section.article_words
      counts -> Enum.sum(counts) / length(counts)
    end
  end

  ## The credit left

  @doc "The credit left, in dollars, or nil when it is not known."
  def balance do
    case last_balance() do
      %Balance{amount: amount, inserted_at: time} when amount != nil -> amount - spent_since(time)
      _unknown -> nil
    end
  end

  defp spent_since(time),
    do: Repo.aggregate(from(s in Spending, where: s.inserted_at > ^time), :sum, :cost) || 0.0

  @doc "Notes that this many dollars are left now. Nil means nobody knows."
  def set_balance(amount), do: Repo.insert!(%Balance{amount: amount && amount / 1})

  @doc "Notes that a call failed for want of credit."
  def ran_out, do: if(not empty?(last_balance()), do: set_balance(0))

  @doc """
  Notes what a call that Claude accepted cost, in dollars. For a batch, which
  is paid as it is worked off, this is what it is expected to cost.
  """
  def spent(cost, batch_id \\ nil) do
    note_new_credit()
    save(cost, batch_id)
  end

  @doc "Notes what a finished batch cost, in place of what was expected."
  def batch_done(batch_id, cost), do: save(cost, batch_id)

  defp save(cost, batch_id) do
    Repo.insert!(%Spending{cost: cost / 1, batch_id: batch_id},
      on_conflict: {:replace, [:cost]},
      conflict_target: :batch_id
    )
  end

  # Called when Claude accepted a call, so there is credit.
  defp note_new_credit do
    last = last_balance()
    monthly = config(:monthly_credit, nil)

    cond do
      monthly && not credit_since?(last_credit(DateTime.utc_now())) ->
        # If more than that was left, some of it was bought, and stays.
        set_balance(max(balance() || 0, monthly))

      empty?(last) ->
        set_balance(nil)

      true ->
        :ok
    end
  end

  defp credit_since?(time) do
    from(b in Balance, where: b.inserted_at >= ^time and (is_nil(b.amount) or b.amount > 0.0))
    |> Repo.exists?()
  end

  defp empty?(last), do: match?(%Balance{amount: +0.0}, last)

  defp last_balance, do: Repo.one(from b in Balance, order_by: [desc: b.id], limit: 1)

  ## For people

  @doc "The state of the credit in words, for `deploy/credit.sh`."
  def report do
    rest = rest_of_month()
    balance = balance()

    """
    Claude credit left:          #{if balance, do: dollars(balance), else: "not known"}
    New credit comes:            #{Calendar.strftime(next_credit(), "%-d %B")}
    Daily articles until then:   #{dollars(rest.articles)}
    New guides until then:       #{dollars(rest.all - rest.articles)}
    Backfill starts above:       #{dollars(@margin * rest.all)}
    Backfill may use now:        #{dollars(room(:backfill))}
    Articles of the day waiting: #{if article_waiting?(), do: "yes", else: "no"}
    """
  end

  defp dollars(amount), do: "$" <> :erlang.float_to_binary(amount / 1, decimals: 2)

  defp config(key, default),
    do: :rnews |> Application.get_env(__MODULE__, []) |> Keyword.get(key) || default
end
