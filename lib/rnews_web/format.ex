defmodule RNewsWeb.Format do
  @moduledoc "Small display helpers for the dashboard."

  @doc """
  "3 minutes ago", "in 2 hours", ...

      iex> RNewsWeb.Format.relative_time(~U[2026-01-01 10:00:00Z], ~U[2026-01-01 12:00:00Z])
      "2 hours ago"

  """
  def relative_time(datetime, now \\ DateTime.utc_now())
  def relative_time(nil, _now), do: "soon"

  def relative_time(%DateTime{} = datetime, now) do
    seconds = DateTime.diff(now, datetime, :second)
    {amount, unit} = unit(abs(seconds))

    cond do
      abs(seconds) < 45 -> "just now"
      seconds > 0 -> "#{amount} #{unit} ago"
      true -> "in #{amount} #{unit}"
    end
  end

  defp unit(s) when s < 3600, do: plural(max(div(s, 60), 1), "minute")
  defp unit(s) when s < 86_400, do: plural(div(s, 3600), "hour")
  defp unit(s), do: plural(div(s, 86_400), "day")

  defp plural(1, unit), do: {1, unit}
  defp plural(n, unit), do: {n, unit <> "s"}
end
