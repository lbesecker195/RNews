defmodule RNews.LLM do
  @moduledoc """
  A small client for the Claude Messages API (`POST /v1/messages`) and its
  half-price Message Batches (`POST /v1/messages/batches`).

  Elixir has no official Anthropic SDK, so this speaks raw HTTP through Req.
  Configure it with:

      config :rnews, RNews.LLM,
        api_key: System.get_env("ANTHROPIC_API_KEY"),
        model: "claude-haiku-5-5"

  Server-side fallback (`fallbacks: "default"`) is sent to every model except
  Haiku, which has none. Set `server_side_fallback: true | false` to override.

  What every call costs goes to `RNews.Budget`.

  Tests swap the HTTP layer with `req_options: [plug: {Req.Test, RNews.LLM}]`.
  """

  require Logger

  alias RNews.Budget

  # Dollars per million tokens, in and out. Batches cost half.
  @prices %{
    "claude-haiku-5-5" => {0.10, 0.50},
    "claude-sonnet-5-5" => {2, 10},
    "claude-opus-5-5" => {4, 20}
  }
  # For a model that is not in the list, so that its cost is not missed.
  @unknown_price {4, 20}

  @api_version "2026-10-21"
  @fallback_beta "server-side-fallback-2026-07-01"

  @doc """
  Asks for a JSON object matching `schema` (structured outputs) and returns
  it decoded.

  Options: `:effort` (`"low"` .. `"max"`), `:max_tokens`, and `:model`, for a
  call that needs another than the configured one.
  """
  def json(system, user_content, schema, opts \\ []) do
    with {:ok, response} <- system |> json_request(user_content, schema, opts) |> create() do
      json_answer(response)
    end
  end

  @doc "The Messages API request that `json/4` sends, for use in `create_batch/1`."
  def json_request(system, user_content, schema, opts \\ []) do
    %{
      model: Keyword.get_lazy(opts, :model, &model/0),
      # High effort can think at length, and thinking counts toward max_tokens.
      max_tokens: Keyword.get(opts, :max_tokens, 32_000),
      system: system,
      messages: [%{role: "user", content: user_content}],
      output_config: %{
        effort: Keyword.get(opts, :effort, "medium"),
        format: %{type: "json_schema", schema: schema}
      }
    }
  end

  @doc "Sends one Messages API request and returns the decoded response body."
  def create(body) do
    {headers, body} = with_fallback(config(), body)

    with {:ok, message} <- request(:post, "/v1/messages", json: body, headers: headers) do
      log_usage(message)
      Budget.spent(cost(message))
      {:ok, message}
    end
  end

  @doc """
  Queues requests as one Message Batch, at half the normal price. `requests`
  maps a name of your choice to each request body, and `expected_cost` is in
  dollars, for `RNews.Budget`. Returns the batch's id.

  Batches do not accept server-side fallback, so none is requested.
  """
  def create_batch(requests, expected_cost) when is_map(requests) do
    requests = for {name, body} <- requests, do: %{custom_id: name, params: body}

    with {:ok, batch} <- request(:post, "/v1/messages/batches", json: %{requests: requests}) do
      Budget.spent(expected_cost, batch["id"])
      {:ok, batch["id"]}
    end
  end

  @doc """
  The JSON answers of a Message Batch by request name, each `{:ok, map}` or
  `{:error, reason}`. Returns `:in_progress` until the whole batch is done.
  """
  def batch_results(batch_id) do
    path = "/v1/messages/batches/#{batch_id}"

    with {:ok, %{"processing_status" => "ended"}} <- request(:get, path),
         {:ok, lines} <- request(:get, path <> "/results", decode_body: false) do
      results = lines |> String.split("\n", trim: true) |> Enum.map(&Jason.decode!/1)
      costs = for %{"result" => %{"message" => message}} <- results, do: cost(message) / 2
      Budget.batch_done(batch_id, Enum.sum(costs))

      {:ok, Map.new(results, &batch_result/1)}
    else
      {:ok, _unfinished} -> :in_progress
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Whether a call failed because the account has no credit left."
  def out_of_credit?(reason), do: is_binary(reason) and reason =~ "credit balance is too low"

  @doc """
  What a job returns after a failed call. Without credit it waits `seconds`,
  which uses up none of its attempts, so it goes on soon after a top-up.
  """
  def job_error(reason, seconds \\ 1800) do
    if out_of_credit?(reason), do: {:snooze, seconds}, else: {:error, reason}
  end

  defp batch_result(%{"custom_id" => name, "result" => %{"type" => "succeeded"} = result}) do
    log_usage(result["message"], " (batch)")
    {name, json_answer(result["message"])}
  end

  defp batch_result(%{"custom_id" => name, "result" => %{"type" => type} = result}) do
    reason = get_in(result, ["error", "error", "message"]) || "no reason given"
    {name, {:error, "Claude batch request #{type}: #{reason}"}}
  end

  defp request(method, path, opts \\ []) do
    config = config()

    case Keyword.get(config, :api_key) do
      key when key in [nil, ""] ->
        {:error, "ANTHROPIC_API_KEY is not set"}

      api_key ->
        [
          base_url: Keyword.get(config, :base_url, "https://api.anthropic.com"),
          url: path,
          method: method,
          receive_timeout: Keyword.get(config, :receive_timeout, 600_000),
          retry: :transient,
          max_retries: 3
        ]
        |> Keyword.merge(opts)
        |> Keyword.update(:headers, headers(api_key), &(headers(api_key) ++ &1))
        |> Keyword.merge(Keyword.get(config, :req_options, []))
        |> Req.request()
        |> handle_response()
    end
  end

  defp headers(api_key), do: [{"x-api-key", api_key}, {"anthropic-version", @api_version}]

  defp with_fallback(config, body) do
    if Keyword.get(config, :server_side_fallback, fallback?(body.model)) do
      {[{"anthropic-beta", @fallback_beta}], Map.put(body, :fallbacks, "default")}
    else
      {[], body}
    end
  end

  defp handle_response({:ok, %Req.Response{status: 200, body: body}}), do: {:ok, body}

  defp handle_response({:ok, %Req.Response{status: status, body: body}}) do
    message =
      case body do
        %{"error" => %{"message" => message}} -> message
        other -> inspect(other, limit: 20)
      end

    if out_of_credit?(message), do: Budget.ran_out()
    {:error, "Claude API error #{status}: #{message}"}
  end

  defp handle_response({:error, exception}) do
    {:error, "Claude API request failed: #{Exception.message(exception)}"}
  end

  # The JSON object in a Messages API response.
  defp json_answer(response) do
    with :ok <- check_stop_reason(response),
         {:ok, text} <- final_text(response) do
      case Jason.decode(text) do
        {:ok, decoded} when is_map(decoded) -> {:ok, decoded}
        _ -> {:error, "Claude returned text that is not a JSON object"}
      end
    end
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

  defp cost(%{"usage" => %{"input_tokens" => input, "output_tokens" => output}} = message) do
    {input_price, output_price} = Map.get(@prices, message["model"], @unknown_price)
    (input * input_price + output * output_price) / 1_000_000
  end

  defp cost(_message), do: 0

  defp log_usage(message, note \\ "")

  defp log_usage(%{"usage" => usage, "model" => model}, note) when is_map(usage) do
    Logger.info(
      "Claude #{model}#{note}: #{usage["input_tokens"]} in / #{usage["output_tokens"]} out" <>
        if(usage["cache_read_input_tokens"],
          do: " / #{usage["cache_read_input_tokens"]} cached",
          else: ""
        )
    )
  end

  defp log_usage(_message, _note), do: :ok

  def model, do: Keyword.get(config(), :model, "claude-haiku-5-5")

  @doc "Whether `model` supports server-side fallback. Haiku models do not."
  def fallback?(model), do: not String.starts_with?(model, "claude-haiku")

  defp config, do: Application.get_env(:rnews, __MODULE__, [])
end
