defmodule RNews.Sites.DomainCheck do
  @moduledoc """
  Checks that a customer's domain is a CNAME for its site's own subdomain.

  The resolver is configurable (`config :rnews, :dns_resolver`) so tests can
  answer DNS queries without the network.
  """

  @callback lookup(domain :: String.t(), type :: :cname | :a) :: [String.t()]

  @doc """
  Returns `:ok` when `domain` is a CNAME for `target`.

  Only a CNAME proves which site the domain owner meant. Every site's
  subdomain resolves to the same wildcard IP, so matching A records would let
  any site claim a domain that points at the platform.
  """
  def check(domain, target) do
    resolver = Application.get_env(:rnews, :dns_resolver, __MODULE__.Inet)
    target = normalize(target)
    cnames = domain |> resolver.lookup(:cname) |> Enum.map(&normalize/1)

    cond do
      target in cnames ->
        :ok

      cnames != [] ->
        {:error, "#{domain} is a CNAME for #{Enum.join(cnames, ", ")}, not #{target}."}

      resolver.lookup(domain, :a) != [] ->
        {:error, "#{domain} has an A record. Replace it with a CNAME record for #{target}."}

      true ->
        {:error, "No CNAME record found for #{domain} yet. DNS changes can take a few minutes."}
    end
  end

  defp normalize(host), do: host |> String.downcase() |> String.trim_trailing(".")

  defmodule Inet do
    @moduledoc false
    @behaviour RNews.Sites.DomainCheck

    @impl true
    def lookup(domain, type) do
      domain
      |> String.to_charlist()
      |> :inet_res.lookup(:in, type, timeout: 5_000)
      |> Enum.map(fn
        ip when is_tuple(ip) -> ip |> :inet.ntoa() |> to_string()
        name -> to_string(name)
      end)
    end
  end
end
