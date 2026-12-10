defmodule RNews.LLM do
  @moduledoc """
  A small client for the Claude Messages API (`POST /v1/messages`).

  Elixir has no official Anthropic SDK, so this speaks raw HTTP through Req.
  Configure it with:

      config :rnews, RNews.LLM,
        api_key: System.get_env("ANTHROPIC_API_KEY"),
        model: "claude-haiku-5-5"

  Server-side fallback (`fallbacks: "default"`) is sent to every model except
  Haiku, which has none. Set `server_side_fallback: true | false` to override.

  Tests swap the HTTP layer with `req_options: [plug: {Req.Test, RNews.LLM}]`.
  """

  require Logger

  @api_version "2026-10-21"
  @fallback_beta "server-side-fallback-2026-07-01"

  @doc """
  Asks for a JSON object matching `schema` (structured outputs) and returns
  it decoded.

  Options: `:effort` (`"low"` .. `"max"`), `:max_tokens`.
  """
  def json(system, user_content, schema, opts \\ []) do
    body =
      %{
        model: model(),
        # High effort can think at length, and thinking counts toward max_tokens.
        max_tokens: Keyword.get(opts, :max_tokens, 32_000),
        system: system,
        messages: [%{role: "user", content: user_content}],
        output_config: %{
          effort: Keyword.get(opts, :effort, "medium"),
          format: %{type: "json_schema", schema: schema}
        }
      }

    with {:ok, response} <- create(body),
         :ok <- check_stop_reason(response),
         {:ok, text} <- final_text(response) do
      case Jason.decode(text) do
        {:ok, decoded} when is_map(decoded) -> {:ok, decoded}
        _ -> {:error, "Claude returned text that is not a JSON object"}
      end
    end
  end

  @doc "Sends one Messages API request and returns the decoded response body."
  def create(body) do
    config = config()

    case Keyword.get(config, :api_key) do
      key when key in [nil, ""] ->
        {:error, "ANTHROPIC_API_KEY is not set"}

      api_key ->
        {headers, body} = with_fallback(config, body)

        [
          base_url: Keyword.get(config, :base_url, "https://api.anthropic.com"),
          url: "/v1/messages",
          method: :post,
          json: body,
          headers: [{"x-api-key", api_key}, {"anthropic-version", @api_version} | headers],
          receive_timeout: Keyword.get(config, :receive_timeout, 600_000),
          retry: :transient,
          max_retries: 3
        ]
        |> Keyword.merge(Keyword.get(config, :req_options, []))
        |> Req.request()
        |> handle_response()
    end
  end

  defp with_fallback(config, body) do
    if Keyword.get(config, :server_side_fallback, fallback?(body.model)) do
      {[{"anthropic-beta", @fallback_beta}], Map.put(body, :fallbacks, "default")}
    else
      {[], body}
    end
  end

  defp handle_response({:ok, %Req.Response{status: 200, body: body}}) when is_map(body) do
    log_usage(body)
    {:ok, body}
  end

  defp handle_response({:ok, %Req.Response{status: status, body: body}}) do
    message =
      case body do
        %{"error" => %{"message" => message}} -> message
        other -> inspect(other, limit: 20)
      end

    {:error, "Claude API error #{status}: #{message}"}
  end

  defp handle_response({:error, exception}) do
    {:error, "Claude API request failed: #{Exception.message(exception)}"}
  end

  defp check_stop_reason(%{"stop_reason" => "refusal"} = response),
    do: {:error, "Claude declined the request (#{refusal_category(response)})"}

  defp check_stop_reason(%{"stop_reason" => "max_tokens"}),
    do: {:error, "Claude ran out of output tokens"}

  defp check_stop_reason(_), do: :ok

  defp final_text(%{"content" => content}) when is_list(content) do
    case for(%{"type" => "text", "text" => text} <- content, do: text) do
      [] -> {:error, "Claude returned no text"}
      texts -> {:ok, Enum.join(texts)}
    end
  end

  defp final_text(_), do: {:error, "Claude returned no content"}

  defp refusal_category(response) do
    get_in(response, ["stop_details", "category"]) || "no category"
  end

  defp log_usage(%{"usage" => usage, "model" => model}) when is_map(usage) do
    Logger.info(
      "Claude #{model}: #{usage["input_tokens"]} in / #{usage["output_tokens"]} out" <>
        if(usage["cache_read_input_tokens"],
          do: " / #{usage["cache_read_input_tokens"]} cached",
          else: ""
        )
    )
  end

  defp log_usage(_), do: :ok

  def model, do: Keyword.get(config(), :model, "claude-haiku-5-5")

  @doc "Whether `model` supports server-side fallback. Haiku models do not."
  def fallback?(model), do: not String.starts_with?(model, "claude-haiku")

  defp config, do: Application.get_env(:rnews, __MODULE__, [])
end
