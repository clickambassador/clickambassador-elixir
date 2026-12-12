defmodule ClickAmbassador.Response do
  @moduledoc """
  A successful answer before it is turned into structs: what `ClickAmbassador.raw_request/4` returns.
  `body` is the decoded JSON, or the text of a CSV report.
  """

  defstruct [:status, :body, headers: %{}]

  @type t :: %__MODULE__{status: pos_integer(), headers: %{optional(String.t()) => [String.t()]}, body: term()}

  @doc "The first value of a response header (name in lower case), or `nil`."
  @spec header(t(), String.t()) :: String.t() | nil
  def header(%__MODULE__{headers: headers}, name), do: headers |> Map.get(name, []) |> List.first()

  @doc "The request id the API sent, when it sent one."
  @spec request_id(t()) :: String.t() | nil
  def request_id(%__MODULE__{} = r), do: header(r, "x-request-id") || header(r, "request-id") || header(r, "cf-ray")

  @doc "True when the API answered a dry run: nothing was changed."
  @spec dry_run?(t()) :: boolean()
  def dry_run?(%__MODULE__{} = r), do: header(r, "x-dry-run") == "true"

  @doc "True when the API replayed the stored result of an earlier call with the same Idempotency-Key."
  @spec idempotent_replay?(t()) :: boolean()
  def idempotent_replay?(%__MODULE__{} = r), do: header(r, "idempotency-replayed") == "true"
end
