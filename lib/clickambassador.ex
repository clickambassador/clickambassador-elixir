defmodule ClickAmbassador do
  @moduledoc """
  Official Elixir client for the [Click Ambassador](https://clickambassador.com) API.

      client = ClickAmbassador.new()                        # token from CLICKAMBASSADOR_API_KEY
      business = ClickAmbassador.new(api_key: "ca_org_…")   # acts inside one organization
      creator = ClickAmbassador.new(api_key: "ca_cre_…")    # acts as one creator

      {:ok, me} = ClickAmbassador.Me.get(client)
      {:ok, page} = ClickAmbassador.Campaigns.list(client, %{status: "active"})
      campaigns = client |> ClickAmbassador.Campaigns.list_all() |> Enum.to_list()

  Every operation of the API is a function in a module named after its id: `campaigns.program.check` is
  `ClickAmbassador.Campaigns.Program.check/4`, `creator.publications.submit` is
  `ClickAmbassador.Creator.Publications.submit/3`, the public marketplace reads are under
  `ClickAmbassador.Public`. Each returns `{:ok, value}` or `{:error, %ClickAmbassador.Error{}}` and has a bang
  twin that returns the value or raises. `request/4` reaches any operation by id.

  ## Parameters

  Path parameters are positional arguments. Query parameters and body fields go in one `params` map (or keyword
  list). Atom keys are the Elixir spelling of a field and are sent in the API's camelCase at any depth
  (`budget_cents:` is sent as `budgetCents`); string keys are sent exactly as written.

  ## Options

  The last argument of every call:

    * `:idempotency_key` - sent as `Idempotency-Key` on a mutating call; a fresh UUID when absent
    * `:dry_run` - `true` validates and answers as the real call would, changing nothing (operations that support it)
    * `:api_key` - another token for this call (for example a campaign's conversion secret)
    * `:timeout` - milliseconds to wait for the answer of one attempt
    * `:max_retries` - retries after the first attempt
    * `:headers` - extra request headers, for example `[{"accept", "text/csv"}]`
  """

  alias ClickAmbassador.{Client, Error, Response}
  alias ClickAmbassador.Generated.Operations

  @doc """
  Builds a client.

    * `:api_key` - an organization token (`ca_org_…`) or a personal creator token (`ca_cre_…`). Defaults to the
      `CLICKAMBASSADOR_API_KEY` environment variable. The public marketplace reads need none.
    * `:base_url` - defaults to `CLICKAMBASSADOR_BASE_URL`, then `https://clickambassador.com`
    * `:timeout` - milliseconds to wait for the answer of one attempt (default 30000)
    * `:max_retries` - retries on 429, 5xx and network errors (default 2)
    * `:backoff_base` - base of the exponential backoff in milliseconds (default 500)
    * `:req_options` - options merged into every `Req` request (for example `plug:` in tests)
  """
  @spec new(keyword()) :: Client.t()
  def new(opts \\ []), do: Client.new(opts)

  @doc "Version of this library."
  @spec version() :: String.t()
  def version, do: Client.version()

  @doc "Version of the API document this library was generated from."
  @spec api_version() :: String.t()
  def api_version, do: Operations.api_version()

  @doc """
  The generated table of every operation by id: method, path, audience, scopes and flags
  (`:mutates`, `:idempotent`, `:destructive`, `:moves_money`, `:supports_dry_run`, `:public`).
  """
  @spec operations() :: %{optional(String.t()) => map()}
  def operations, do: Operations.all()

  @doc """
  Calls any operation by its id with one flat map of parameters: path parameters, query parameters and body
  fields together, as the API's operations index names them. Returns the decoded JSON body.

      {:ok, %{"data" => me}} = ClickAmbassador.request(client, "me.get")
      {:ok, page} = ClickAmbassador.request(client, "campaigns.list", %{status: "active", limit: 50})
  """
  @spec request(Client.t(), String.t(), Client.params(), keyword()) :: {:ok, term()} | {:error, Error.t()}
  def request(%Client{} = client, operation_id, params \\ %{}, opts \\ []) do
    with {:ok, response} <- raw_request(client, operation_id, params, opts), do: {:ok, response.body}
  end

  @doc "Like `request/4`, but returns the body or raises `ClickAmbassador.Error`."
  @spec request!(Client.t(), String.t(), Client.params(), keyword()) :: term()
  def request!(%Client{} = client, operation_id, params \\ %{}, opts \\ []) do
    Client.unwrap!(request(client, operation_id, params, opts))
  end

  @doc """
  Like `request/4`, but returns the whole `ClickAmbassador.Response`: status, headers and body. Use it with
  `headers: [{"accept", "text/csv"}]` for the CSV reports.
  """
  @spec raw_request(Client.t(), String.t(), Client.params(), keyword()) :: {:ok, Response.t()} | {:error, Error.t()}
  def raw_request(%Client{} = client, operation_id, params \\ %{}, opts \\ []) do
    Client.execute(client, operation_id, %{}, params, opts)
  end
end
