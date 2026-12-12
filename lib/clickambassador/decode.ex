defmodule ClickAmbassador.Decode do
  @moduledoc false
  # Helpers the generated `from_map/1` functions use. All of them pass `nil` through.

  @spec datetime(term()) :: DateTime.t() | nil
  def datetime(nil), do: nil

  def datetime(value) when is_binary(value) do
    {:ok, datetime, _offset} = DateTime.from_iso8601(value)
    datetime
  end

  @spec list(term(), (term() -> term())) :: list() | nil
  def list(nil, _fun), do: nil
  def list(values, fun) when is_list(values), do: Enum.map(values, fun)

  @spec map(term(), (term() -> term())) :: map() | nil
  def map(nil, _fun), do: nil
  def map(%{} = values, fun), do: Map.new(values, fn {k, v} -> {k, fun.(v)} end)
end
