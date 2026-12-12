defmodule ClickAmbassador.Error do
  @moduledoc """
  Every failure this library returns (`{:error, %ClickAmbassador.Error{}}`) or raises (bang functions).

  `code` is the API's `error.code` as an atom:

  | `code` | Status | Meaning |
  | --- | --- | --- |
  | `:invalid` | 422 | Input fails its schema or the domain rejects it; `details` lists the fields |
  | `:unauthorized` | 401 | No token, or one that is unknown, revoked or expired |
  | `:forbidden` | 403 | Missing scope, wrong audience, role too low, daily cap reached |
  | `:not_found` | 404 | No such thing, or it belongs to another organization or creator |
  | `:conflict` | 409 | The state machine refuses, or an Idempotency-Key was reused for another request |
  | `:rate_limited` | 429 | More than 600 requests in a minute for this token |
  | `:unsupported` | 501 | The platform cannot do it; never answered with invented data |
  | `:internal` | 500 | A fault on the API's side |
  | `:connection` | none | Raised locally: the request never got an answer |
  | `:decoding` | none | Raised locally: the answer did not have the expected shape |
  | `:unknown` | any | A code this version does not know; see `raw_code` |
  """

  defexception [:code, :raw_code, :status, :message, :request_id, :retry_after, details: []]

  @type code ::
          :unauthorized
          | :forbidden
          | :not_found
          | :invalid
          | :conflict
          | :rate_limited
          | :unsupported
          | :internal
          | :connection
          | :decoding
          | :unknown

  @type t :: %__MODULE__{
          code: code(),
          raw_code: String.t(),
          status: pos_integer() | nil,
          message: String.t(),
          details: [%{path: String.t(), message: String.t()}],
          request_id: String.t() | nil,
          retry_after: number() | nil
        }

  @codes ~w(unauthorized forbidden not_found invalid conflict rate_limited unsupported internal)
  @by_status %{
    401 => "unauthorized",
    403 => "forbidden",
    404 => "not_found",
    409 => "conflict",
    422 => "invalid",
    429 => "rate_limited",
    501 => "unsupported"
  }

  @doc false
  @spec local(code(), String.t()) :: t()
  def local(code, message), do: %__MODULE__{code: code, raw_code: Atom.to_string(code), message: message}

  @doc false
  @spec from_response(pos_integer(), term(), String.t() | nil, number() | nil) :: t()
  def from_response(status, body, request_id, retry_after) do
    {raw, message, details} =
      case body do
        %{"error" => %{"code" => code} = error} when is_binary(code) ->
          {code, to_string(error["message"] || "HTTP #{status}"), details(error["details"])}

        # Not the API's envelope (a proxy or gateway answered): map the status.
        _ ->
          {Map.get(@by_status, status, if(status >= 500, do: "internal", else: "unknown")), "HTTP #{status}", []}
      end

    %__MODULE__{
      code: if(raw in @codes, do: String.to_atom(raw), else: :unknown),
      raw_code: raw,
      status: status,
      message: message,
      details: details,
      request_id: request_id,
      retry_after: retry_after
    }
  end

  defp details(list) when is_list(list) do
    for %{} = d <- list, do: %{path: to_string(d["path"] || ""), message: to_string(d["message"] || "")}
  end

  defp details(_), do: []

  @impl true
  def message(%__MODULE__{} = e) do
    fields = Enum.map_join(e.details, "", fn d -> "\n  #{d.path}: #{d.message}" end)
    status = if e.status, do: ", status #{e.status}", else: ""
    request = if e.request_id, do: " [request #{e.request_id}]", else: ""
    "#{e.raw_code}#{status}: #{e.message}#{fields}#{request}"
  end
end
