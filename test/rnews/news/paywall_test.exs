defmodule RNews.News.PaywallTest do
  use ExUnit.Case, async: true
  doctest RNews.News.Paywall

  alias RNews.News.Paywall

  test "the list holds bare domains, each once" do
    for site <- Paywall.sites() do
      assert site =~ ~r/^[a-z0-9-]+(\.[a-z0-9-]+)+$/
      refute String.starts_with?(site, "www.")
      [_ | parent] = String.split(site, ".")
      refute Paywall.site?(Enum.join(parent, ".")), "#{site} is covered twice"
    end
  end

  test "covers a listed site and its subdomains only" do
    assert Paywall.site?("wsj.com")
    assert Paywall.site?("asia.nikkei.com")
    refute Paywall.site?("notwsj.com")
    refute Paywall.site?("cnbc.com")
    refute Paywall.site?(nil)
  end
end
