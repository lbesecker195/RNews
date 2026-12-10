defmodule RNews.Sites.HostCache do
  @moduledoc """
  A short-lived ETS cache from request host to site, so serving a news site
  does not cost a database query per request just to find out which site it
  is. Any site change clears the whole cache; entries otherwise expire after
  `ttl/0` milliseconds.
  """
  use GenServer

  @table __MODULE__

  def start_link(_opts), do: GenServer.start_link(__MODULE__, :ok, name: __MODULE__)

  @doc "Returns the cached value for `host`, computing and caching it on a miss."
  def fetch(host, fun) do
    now = System.monotonic_time(:millisecond)

    case lookup(host) do
      {:ok, value, expires_at} when expires_at > now ->
        value

      _ ->
        value = fun.()
        insert(host, value, now + ttl())
        value
    end
  end

  def clear do
    if :ets.whereis(@table) != :undefined, do: :ets.delete_all_objects(@table)
    :ok
  end

  defp ttl, do: Application.get_env(:rnews, :host_cache_ttl, 60_000)

  defp lookup(host) do
    case :ets.whereis(@table) do
      :undefined ->
        :miss

      _ ->
        case :ets.lookup(@table, host) do
          [{^host, value, expires_at}] -> {:ok, value, expires_at}
          [] -> :miss
        end
    end
  end

  defp insert(host, value, expires_at) do
    if :ets.whereis(@table) != :undefined, do: :ets.insert(@table, {host, value, expires_at})
  end

  @impl true
  def init(:ok) do
    :ets.new(@table, [:named_table, :public, :set, read_concurrency: true])
    {:ok, nil}
  end
end
