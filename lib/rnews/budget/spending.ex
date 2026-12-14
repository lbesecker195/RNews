defmodule RNews.Budget.Spending do
  @moduledoc """
  What a call to Claude cost, in dollars. One for a batch (`batch_id`) has the
  expected cost until the batch is done.
  """
  use Ecto.Schema

  schema "api_spendings" do
    field :cost, :float
    field :batch_id, :string

    timestamps(type: :utc_datetime_usec, updated_at: false)
  end
end
