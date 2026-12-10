# :crawler tests drive real headless Chrome; run them with `mix test --only crawler`.
ExUnit.start(exclude: [:crawler])
Ecto.Adapters.SQL.Sandbox.mode(RNews.Repo, :manual)
