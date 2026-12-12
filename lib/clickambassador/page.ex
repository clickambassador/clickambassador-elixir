defmodule ClickAmbassador.PageInfo do
  @moduledoc """
  The `pagination` object of a list answer. The API has three shapes (offset with `total`, offset with
  `has_more`, and `page` with `has_more`); the fields a list does not send are `nil`.
  """

  defstruct [:limit, :offset, :total, :has_more, :page, :page_size]

  @type t :: %__MODULE__{
          limit: integer() | nil,
          offset: integer() | nil,
          total: integer() | nil,
          has_more: boolean() | nil,
          page: integer() | nil,
          page_size: integer() | nil
        }

  @doc false
  @spec from_map(map()) :: t()
  def from_map(%{} = map) do
    %__MODULE__{
      limit: map["limit"],
      offset: map["offset"],
      total: map["total"],
      has_more: map["hasMore"],
      page: map["page"],
      page_size: map["pageSize"]
    }
  end
end

defmodule ClickAmbassador.Page do
  @moduledoc "One page of a list: `data` and its `pagination`."

  defstruct data: [], pagination: %ClickAmbassador.PageInfo{}

  @type t(item) :: %__MODULE__{data: [item], pagination: ClickAmbassador.PageInfo.t()}
  @type t :: t(term())

  @doc false
  @spec from_map(map(), (term() -> term())) :: t()
  def from_map(%{"data" => data, "pagination" => %{} = pagination}, item) when is_list(data) do
    %__MODULE__{data: Enum.map(data, item), pagination: ClickAmbassador.PageInfo.from_map(pagination)}
  end
end
