defmodule RNews.LLMTest do
  use ExUnit.Case, async: true

  import RNews.SitesFixtures

  alias RNews.LLM

  test "json/4 sends structured-output requests and decodes the answer" do
    test_pid = self()

    Req.Test.stub(LLM, fn conn ->
      {:ok, raw, conn} = Plug.Conn.read_body(conn)
      send(test_pid, {:request, conn.req_headers, Jason.decode!(raw)})
      Req.Test.json(conn, claude_text(%{"ok" => true}))
    end)

    assert {:ok, %{"ok" => true}} = LLM.json("sys", "hi", %{type: "object"}, effort: "low")

    assert_received {:request, headers, body}
    assert {"anthropic-version", "2026-10-21"} in headers
    assert {"x-api-key", "test-key"} in headers
    assert body["model"] == "claude-haiku-5-5"

    # Haiku 5.5 has no server-side fallback, so none is requested.
    refute Map.has_key?(body, "fallbacks")
    refute Enum.any?(headers, fn {name, _} -> name == "anthropic-beta" end)

    assert body["output_config"] == %{
             "effort" => "low",
             "format" => %{"type" => "json_schema", "schema" => %{"type" => "object"}}
           }

    refute Map.has_key?(body, "thinking")
  end

  test "fallback?/1 is on for every model but Haiku" do
    refute LLM.fallback?("claude-haiku-5-5")
    assert LLM.fallback?("claude-opus-5-5")
    assert LLM.fallback?("claude-sonnet-5-5")
  end

  test "refusals and API errors become error tuples" do
    Req.Test.stub(LLM, fn conn ->
      Req.Test.json(conn, %{
        "stop_reason" => "refusal",
        "stop_details" => %{"category" => "cyber"},
        "content" => []
      })
    end)

    assert {:error, "Claude declined the request (cyber)"} = LLM.json("s", "u", %{})

    Req.Test.stub(LLM, fn conn ->
      conn
      |> Plug.Conn.put_status(400)
      |> Req.Test.json(%{"error" => %{"message" => "bad schema"}})
    end)

    assert {:error, "Claude API error 400: bad schema"} = LLM.json("s", "u", %{})
  end
end
