defmodule ClickAmbassador.ClientTest do
  use ExUnit.Case, async: true

  alias ClickAmbassador.{Campaigns, Error, Fixture, Models, Page}

  @empty_page %{data: [], pagination: %{limit: 25, offset: 0, total: 0}}

  defp error(code), do: %{error: %{code: code, message: "no", details: [%{path: "name", message: "Required"}]}}

  defp campaign(id) do
    %{id: id, name: "n", type: "clipping", status: "active", accessMode: "public", currency: "USD"}
    |> Map.merge(%{budgetCents: 1, paidCents: 0, createdAt: "2026-01-02T03:04:05.678Z"})
    |> Map.merge(%{spendCents: 0, participants: 0, views: 0, conversions: 0})
  end

  test "sends the token and user agent, and no Idempotency-Key on reads" do
    client = Fixture.client([[body: @empty_page]])
    assert {:ok, %Page{data: []}} = Campaigns.list(client, status: "active")
    assert [request] = Fixture.requests()
    assert request.path == "/api/v1/campaigns"
    assert request.query == %{"status" => "active"}
    assert request.headers["authorization"] == "Bearer ca_org_test"
    assert request.headers["user-agent"] == "clickambassador-elixir/#{ClickAmbassador.version()}"
    refute Map.has_key?(request.headers, "idempotency-key")
  end

  test "a mutation gets one Idempotency-Key, kept across retries" do
    replies = [[status: 503, body: error("internal")], {:transport_error, :closed}, [body: %{data: %{marked: 1}}]]
    assert {:ok, _} = ClickAmbassador.request(Fixture.client(replies), "notifications.mark_read")
    assert [a, b, c] = Fixture.requests()
    assert a.headers["idempotency-key"] =~ ~r/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/
    assert a.headers["idempotency-key"] == b.headers["idempotency-key"]
    assert b.headers["idempotency-key"] == c.headers["idempotency-key"]
  end

  test "the caller's Idempotency-Key wins" do
    client = Fixture.client([[body: %{data: %{}}]])
    assert {:ok, _} = ClickAmbassador.request(client, "notifications.mark_read", %{}, idempotency_key: "mine")
    assert [%{headers: %{"idempotency-key" => "mine"}}] = Fixture.requests()
  end

  test "retries a rate limit, then gives up with a typed error" do
    headers = [{"retry-after", "0"}, {"x-request-id", "req_1"}]
    client = Fixture.client([[status: 429, body: error("rate_limited"), headers: headers]])
    assert {:error, %Error{code: :rate_limited, status: 429, request_id: "req_1"} = e} = Campaigns.list(client)
    assert e.retry_after == 0.0
    # first attempt + max_retries
    assert length(Fixture.requests()) == 3
    assert_raise Error, ~r/rate_limited, status 429/, fn -> Campaigns.list!(client) end
  end

  test "does not retry client errors or unsupported, and maps each code" do
    cases = [{422, :invalid}, {404, :not_found}, {501, :unsupported}, {401, :unauthorized}, {403, :forbidden}]

    for {status, code} <- cases ++ [{409, :conflict}] do
      client = Fixture.client([[status: status, body: error(Atom.to_string(code))]])
      assert {:error, %Error{code: ^code, status: ^status, details: [%{path: "name"}]}} = Campaigns.list(client)
      assert length(Fixture.requests()) == 1
    end
  end

  test "an error that is not the API envelope is mapped from the status" do
    client = Fixture.client([[status: 404, body: "<html>"]])
    assert {:error, %Error{code: :not_found}} = ClickAmbassador.Me.get(client)
  end

  test "a response of the wrong shape is a decoding error" do
    client = Fixture.client([[body: %{data: 3}]])
    assert {:error, %Error{code: :decoding}} = ClickAmbassador.Me.get(client)
  end

  test "atom keys are sent in camelCase at any depth, string keys as written, cents stay integers" do
    f = Fixture.new("campaigns.update")

    params = %{
      name: "New",
      budget_cents: 1500,
      starts_at: ~U[2026-01-02 03:04:05Z],
      config: %{"my key" => 1, hold_days: 3}
    }

    assert {:ok, %Models.Campaign{}} = Campaigns.update(f.client, "c 1", params)
    assert [request] = Fixture.requests()
    assert request.path == "/api/v1/campaigns/c%201"

    assert Jason.decode!(request.body) == %{
             "name" => "New",
             "budgetCents" => 1500,
             "startsAt" => "2026-01-02T03:04:05Z",
             "config" => %{"my key" => 1, "holdDays" => 3}
           }
  end

  test "dry_run adds the query parameter" do
    f = Fixture.new("campaigns.publish")
    assert {:ok, _} = Campaigns.publish(f.client, "c1", %{}, dry_run: true)
    assert [%{query: %{"dry_run" => "true"}}] = Fixture.requests()
  end

  test "request/4 routes path, query and body" do
    client = Fixture.client([[body: %{data: %{id: "c1"}}]])

    assert {:ok, %{"data" => %{"id" => "c1"}}} =
             ClickAmbassador.request(client, "campaigns.update", id: "c1", name: "New")

    assert [%{path: "/api/v1/campaigns/c1", body: ~s({"name":"New"})}] = Fixture.requests()

    assert {:ok, _} = ClickAmbassador.request(client, "campaigns.list", %{status: "draft", limit: 5})
    assert [%{query: %{"status" => "draft", "limit" => "5"}, body: ""}] = Fixture.requests()

    assert {:error, %Error{code: :invalid}} = ClickAmbassador.request(client, "campaigns.nope")
    assert {:error, %Error{code: :invalid}} = ClickAmbassador.request(client, "campaigns.update", %{name: "x"})
    assert {:error, %Error{code: :invalid}} = ClickAmbassador.request(client, "campaigns.list", %{nope: 1})
  end

  test "list_all walks offset pages until the total is reached" do
    page = fn ids, offset ->
      [body: %{data: Enum.map(ids, &campaign/1), pagination: %{limit: 2, offset: offset, total: 3}}]
    end

    client = Fixture.client([page.(["a", "b"], 0), page.(["c"], 2)])
    assert client |> Campaigns.list_all(limit: 2) |> Enum.map(& &1.id) == ["a", "b", "c"]

    assert Enum.map(Fixture.requests(), & &1.query) == [
             %{"limit" => "2", "offset" => "0"},
             %{"limit" => "2", "offset" => "2"}
           ]
  end

  test "list_all walks numbered pages until hasMore is false, and is lazy" do
    card = Fixture.new("public.campaigns.list").spec["response"]["data"]
    page = fn n, more -> [body: %{data: card, pagination: %{page: n, pageSize: 1, hasMore: more}}] end
    client = Fixture.client([page.(1, true), page.(2, false)])
    stream = ClickAmbassador.Public.Campaigns.list_all(client)
    assert Fixture.requests() == []

    assert [%Models.PublicCampaignCard{} = first, _] = Enum.to_list(stream)
    assert %DateTime{} = first.starts_at
    assert Enum.map(Fixture.requests(), & &1.query) == [%{"page" => "1"}, %{"page" => "2"}]
  end

  test "the operation table matches the vendored document" do
    assert ClickAmbassador.operations()["campaigns.fund"].moves_money
    assert ClickAmbassador.operations()["public.campaigns.list"].public
    assert ClickAmbassador.api_version() != ""
  end
end
