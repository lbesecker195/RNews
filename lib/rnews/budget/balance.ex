defmodule RNews.Budget.Balance do
  @moduledoc """
  The Claude credit that was left at some time, in dollars. An `amount` of nil
  means that credit was added, and nobody has said how much.
  """
  use Ecto.Schema

  schema "api_balances" do
    field :amount, :float

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
