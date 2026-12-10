defmodule RNews.FakeDNS do
  @moduledoc """
  DNS answers for tests. Set them with

      RNews.FakeDNS.put(%{{"news.example.com", :cname} => ["sites.localhost"]})

  Answers live in the application env so LiveView processes see them too;
  tests that use this module must not be async.
  """
  @behaviour RNews.Sites.DomainCheck

  def put(records), do: Application.put_env(:rnews, :fake_dns_records, records)
  def reset, do: Application.delete_env(:rnews, :fake_dns_records)

  @impl true
  def lookup(domain, type) do
    :rnews |> Application.get_env(:fake_dns_records, %{}) |> Map.get({domain, type}, [])
  end
end
