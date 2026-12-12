defmodule ClickAmbassador.Fixture do
  @moduledoc """
  Test support. `client/1` builds a client whose HTTP layer is a plug that answers from a list of replies in
  order (the last one repeats) and sends every request to the test process as `{:request, map}`.
  `new/1` serves the request and response the generator derived from the API document for one operation
  (test/fixtures/operations.json).
  """

  import ExUnit.Assertions

  @fixtures "test/fixtures/operations.json" |> File.read!() |> Jason.decode!()
  @external_resource "test/fixtures/operations.json"

  defstruct [:spec, :client, :params]

  @spec client([keyword() | {:transport_error, atom()}], keyword()) :: ClickAmbassador.Client.t()
  def client(replies, opts \\ []) do
    test = self()
    counter = :counters.new(1, [])

    plug = fn conn ->
      {:ok, body, conn} = Plug.Conn.read_body(conn)
      request = %{method: conn.method, path: conn.request_path, query: URI.decode_query(conn.query_string)}
      send(test, {:request, Map.merge(request, %{body: body, headers: Map.new(conn.req_headers)})})
      index = :counters.get(counter, 1)
      :counters.add(counter, 1, 1)

      reply(conn, Enum.at(replies, index) || List.last(replies))
    end

    ClickAmbassador.new(
      [api_key: "ca_org_test", base_url: "https://api.test", backoff_base: 0, req_options: [plug: plug]] ++ opts
    )
  end

  defp reply(conn, {:transport_error, reason}), do: Req.Test.transport_error(conn, reason)

  defp reply(conn, reply) do
    conn = Enum.reduce(reply[:headers] || [], conn, fn {k, v}, c -> Plug.Conn.put_resp_header(c, k, v) end)
    conn = Plug.Conn.put_status(conn, reply[:status] || 200)

    case reply[:body] do
      text when is_binary(text) -> Plug.Conn.send_resp(conn, conn.status, text)
      json -> Req.Test.json(conn, json)
    end
  end

  @spec requests() :: [map()]
  def requests do
    receive do
      {:request, request} -> [request | requests()]
    after
      0 -> []
    end
  end

  @spec new(String.t()) :: %__MODULE__{}
  def new(id) do
    spec = Map.fetch!(@fixtures, id)
    body = if is_map(spec["body"]), do: spec["body"], else: %{}

    %__MODULE__{
      spec: spec,
      client: client([[status: spec["status"], body: spec["response"]]]),
      params: Map.merge(spec["query"], body)
    }
  end

  @doc "The one request that was sent must be the one the API document describes."
  @spec verify(%__MODULE__{}) :: :ok
  def verify(%__MODULE__{spec: spec}) do
    assert [request] = requests()
    assert request.method == spec["method"]

    path = Enum.reduce(spec["pathParams"], spec["path"], fn {k, v}, acc -> String.replace(acc, "{#{k}}", v) end)
    assert request.path == path
    assert request.query == Map.new(spec["query"], fn {k, v} -> {k, to_string(v)} end)

    if spec["body"], do: assert(Jason.decode!(request.body) == spec["body"]), else: assert(request.body == "")
    assert Map.has_key?(request.headers, "idempotency-key") == (spec["method"] != "GET")
    :ok
  end
end
