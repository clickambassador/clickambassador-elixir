defmodule ClickAmbassador.Client do
  @moduledoc """
  The client: the token, the base URL and the transport settings. Build one with `ClickAmbassador.new/1`
  and pass it as the first argument of every call.
  """

  alias ClickAmbassador.{Error, Page, Response}
  alias ClickAmbassador.Generated.Operations

  @default_base_url "https://clickambassador.com"
  @version Mix.Project.config()[:version]

  defstruct api_key: nil,
            base_url: @default_base_url,
            timeout: 30_000,
            max_retries: 2,
            backoff_base: 500,
            req_options: []

  @type t :: %__MODULE__{
          api_key: String.t() | nil,
          base_url: String.t(),
          timeout: pos_integer(),
          max_retries: non_neg_integer(),
          backoff_base: non_neg_integer(),
          req_options: keyword()
        }

  @type params :: map() | keyword()
  @type result(value) :: {:ok, value} | {:error, Error.t()}

  @doc false
  @spec version() :: String.t()
  def version, do: @version

  @doc false
  @spec new(keyword()) :: t()
  def new(opts) do
    %__MODULE__{
      api_key: present(opts[:api_key]) || present(System.get_env("CLICKAMBASSADOR_API_KEY")),
      base_url:
        String.trim_trailing(
          present(opts[:base_url]) || present(System.get_env("CLICKAMBASSADOR_BASE_URL")) || @default_base_url,
          "/"
        ),
      timeout: Keyword.get(opts, :timeout, 30_000),
      max_retries: Keyword.get(opts, :max_retries, 2),
      backoff_base: Keyword.get(opts, :backoff_base, 500),
      req_options: Keyword.get(opts, :req_options, [])
    }
  end

  defp present(value) when value in [nil, ""], do: nil
  defp present(value), do: value

  @doc false
  # Runs an operation and builds the typed value from the JSON body.
  @spec call(t(), String.t(), map(), params(), keyword(), (term() -> value)) :: result(value) when value: term()
  def call(%__MODULE__{} = client, operation_id, path, params, opts, decode) do
    with {:ok, response} <- execute(client, operation_id, path, params, opts) do
      decode(response, decode)
    end
  end

  defp decode(%Response{} = response, decode) do
    {:ok, decode.(response.body)}
  rescue
    e ->
      message = "Could not decode the response: " <> Exception.message(e)
      {:error, %{Error.local(:decoding, message) | status: response.status, request_id: Response.request_id(response)}}
  end

  @doc false
  @spec unwrap!(result(value)) :: value when value: term()
  def unwrap!({:ok, value}), do: value
  def unwrap!({:error, %Error{} = error}), do: raise(error)

  @doc false
  # Every item of a paginated list, fetched page by page as the stream is consumed. Raises on failure.
  @spec stream(t(), String.t(), map(), params(), keyword(), :offset | :page, (term() -> term())) :: Enumerable.t()
  def stream(%__MODULE__{} = client, operation_id, path, params, opts, style, item) do
    params = wire_params(params)
    start = %{offset: to_int(params["offset"], 0), page: to_int(params["page"], 1)}

    Stream.resource(
      fn -> start end,
      fn
        :done ->
          {:halt, :done}

        at ->
          position = if style == :offset, do: %{"offset" => at.offset}, else: %{"page" => at.page}
          decode = &Page.from_map(&1, item)
          page = unwrap!(call(client, operation_id, path, Map.merge(params, position), opts, decode))
          count = length(page.data)
          next = %{offset: at.offset + count, page: at.page + 1}
          {page.data, if(last_page?(page.pagination, count, at.offset), do: :done, else: next)}
      end,
      fn _ -> :ok end
    )
  end

  defp last_page?(_info, 0, _offset), do: true
  defp last_page?(%{has_more: more}, _count, _offset) when is_boolean(more), do: not more

  defp last_page?(%{total: total} = info, count, offset) when is_integer(total),
    do: (info.offset || offset) + count >= total

  defp last_page?(%{limit: limit}, count, _offset) when is_integer(limit), do: count < limit
  defp last_page?(_info, _count, _offset), do: false

  defp to_int(value, _default) when is_integer(value), do: value
  defp to_int(value, _default) when is_binary(value), do: String.to_integer(value)
  defp to_int(_value, default), do: default

  @doc false
  # Sends one operation: routes the parameters, adds the token and the Idempotency-Key, retries, maps errors.
  @spec execute(t(), String.t(), map(), params(), keyword()) :: result(Response.t())
  def execute(%__MODULE__{} = client, operation_id, path, params, opts) do
    with {:ok, op} <- operation(operation_id),
         {:ok, path, params} <- path_params(op, path, wire_params(params)),
         {:ok, query, body} <- split(op, params) do
      client |> req_options(op, path, query, body, opts) |> Req.request() |> result()
    end
  end

  defp req_options(client, op, path, query, body, opts) do
    key = if op.mutates, do: opts[:idempotency_key] || uuid4()

    [
      method: String.to_existing_atom(String.downcase(op.method)),
      url: client.base_url <> expand(op.path, path),
      params: if(opts[:dry_run], do: Map.put(query, "dry_run", "true"), else: query),
      headers: headers(client, opts, key),
      receive_timeout: opts[:timeout] || client.timeout,
      retry: &retry(&1, &2, client.backoff_base),
      max_retries: max_retries(client, op, key, opts),
      retry_log_level: false
    ]
    |> Keyword.merge(if(body, do: [json: body], else: []))
    |> Keyword.merge(client.req_options)
  end

  # A retry is safe only when repeating cannot act twice: a read, or a call the server deduplicates by key.
  defp max_retries(_client, %{mutates: true, idempotent: false}, nil, _opts), do: 0
  defp max_retries(client, _op, _key, opts), do: opts[:max_retries] || client.max_retries

  defp operation(id) do
    case Operations.get(id) do
      nil -> {:error, Error.local(:invalid, "Unknown operation id: #{id}")}
      op -> {:ok, op}
    end
  end

  # Path parameters come from the typed function's arguments, or from the flat params of `request/4`.
  defp path_params(op, given, params) do
    Enum.reduce_while(op.path_parameters, {:ok, %{}, params}, fn name, {:ok, path, rest} ->
      case Map.get(given, name) || Map.get(rest, name) do
        nil -> {:halt, {:error, Error.local(:invalid, "#{op.id} needs the path parameter `#{name}`")}}
        value -> {:cont, {:ok, Map.put(path, name, to_string(value)), Map.delete(rest, name)}}
      end
    end)
  end

  defp split(op, params) do
    {query, rest} = Map.split(params, op.query_parameters)
    query = for {k, v} <- query, v != nil, into: %{}, do: {k, query_value(v)}

    cond do
      op.has_body -> {:ok, query, rest}
      rest == %{} -> {:ok, query, nil}
      true -> {:error, Error.local(:invalid, "#{op.id} takes no parameter named #{Enum.join(Map.keys(rest), ", ")}")}
    end
  end

  defp query_value(%DateTime{} = v), do: DateTime.to_iso8601(v)
  defp query_value(%Date{} = v), do: Date.to_iso8601(v)
  defp query_value(v), do: to_string(v)

  defp expand(template, path) do
    Enum.reduce(path, template, fn {name, value}, acc ->
      String.replace(acc, "{#{name}}", URI.encode(value, &URI.char_unreserved?/1))
    end)
  end

  defp headers(client, opts, key) do
    token = opts[:api_key] || client.api_key

    [{"accept", "application/json"}, {"user-agent", "clickambassador-elixir/#{@version}"}]
    |> Kernel.++(if token, do: [{"authorization", "Bearer #{token}"}], else: [])
    |> Kernel.++(if key, do: [{"idempotency-key", key}], else: [])
    |> Kernel.++(for {k, v} <- opts[:headers] || [], do: {String.downcase(to_string(k)), to_string(v)})
    |> Map.new()
  end

  # Waits `Retry-After` when the server names it, otherwise exponential backoff with jitter.
  defp retry(request, %Req.Response{status: status} = response, base)
       when status == 429 or (status >= 500 and status != 501) do
    case retry_after(response) do
      nil -> {:delay, backoff(request, base)}
      seconds -> {:delay, round(min(seconds, 60) * 1000)}
    end
  end

  defp retry(_request, %Req.Response{}, _base), do: false
  defp retry(request, _exception, base), do: {:delay, backoff(request, base)}

  defp backoff(request, base) do
    attempt = Req.Request.get_private(request, :req_retry_count, 0)
    round(min(8000, base * Integer.pow(2, attempt)) * (0.5 + :rand.uniform() / 2))
  end

  defp retry_after(%Req.Response{} = response) do
    with [value | _] <- Req.Response.get_header(response, "retry-after"),
         {seconds, _} <- Float.parse(value) do
      max(seconds, 0.0)
    else
      _ -> nil
    end
  end

  defp result({:ok, %Req.Response{status: status} = response}) when status in 200..299 do
    {:ok, %Response{status: status, headers: response.headers, body: response.body}}
  end

  defp result({:ok, %Req.Response{} = response}) do
    answer = %Response{status: response.status, headers: response.headers, body: response.body}
    body = with body when is_binary(body) <- response.body, {:ok, json} <- Jason.decode(body), do: json
    {:error, Error.from_response(response.status, body, Response.request_id(answer), retry_after(response))}
  end

  defp result({:error, exception}) do
    {:error, Error.local(:connection, "The request did not complete: " <> Exception.message(exception))}
  end

  # Atom keys are the Elixir spelling of a field (`:budget_cents` is sent as `budgetCents`), at any depth.
  # String keys are sent as they are, which is what free-form maps keyed by your own data need.
  defp wire_params(params) when is_list(params), do: wire(Map.new(params))
  defp wire_params(%{} = params), do: wire(params)

  defp wire(%{__struct__: _} = struct), do: struct
  defp wire(%{} = map), do: Map.new(map, fn {k, v} -> {wire_key(k), wire(v)} end)
  defp wire(list) when is_list(list), do: Enum.map(list, &wire/1)
  defp wire(value), do: value

  defp wire_key(key) when is_atom(key) do
    [first | rest] = key |> Atom.to_string() |> String.split("_")
    Enum.join([first | Enum.map(rest, &String.capitalize/1)])
  end

  defp wire_key(key), do: to_string(key)

  defp uuid4 do
    <<a::32, b::16, _::4, c::12, _::2, d::14, e::48>> = :crypto.strong_rand_bytes(16)

    [<<a::32>>, <<b::16>>, <<4::4, c::12>>, <<2::2, d::14>>, <<e::48>>]
    |> Enum.map_join("-", &Base.encode16(&1, case: :lower))
  end
end
