# Click Ambassador for Elixir

The official Elixir library for the [Click Ambassador](https://clickambassador.com) API. Click Ambassador is a
creator-distribution marketplace: businesses run clipping campaigns (paid per verified view) and ambassador campaigns
(paid per referral outcome); creators join, publish, earn and get paid. Everything a business or a creator can do in the
dashboard is an API operation, and this library has all of them.

- Elixir 1.15+, [Req](https://hex.pm/packages/req) as the HTTP client.
- `{:ok, struct} | {:error, %ClickAmbassador.Error{}}` with bang variants, typed structs and typespecs, `Stream` pagination.
- Generated from version **1.0.0** of the API document (`ClickAmbassador.api_version/0`; the snapshot is
  [`openapi/openapi.json`](openapi/openapi.json)).

## Install

The package is not on hex.pm yet. Install it from this repository, pinned to a release tag:

```elixir
# mix.exs
defp deps do
  [
    {:clickambassador, github: "clickambassador/clickambassador-elixir", tag: "v0.1.2"}
  ]
end
```

Once published on hex.pm:

```elixir
{:clickambassador, "~> 0.1"}
```

## Quickstart

Create a token on the Developers page of the dashboard and put it in `CLICKAMBASSADOR_API_KEY`. An organization token
(`ca_org_…`) acts as a member inside one organization; a personal creator token (`ca_cre_…`) acts as one creator.

### As a business

```elixir
client = ClickAmbassador.new()   # or ClickAmbassador.new(api_key: "ca_org_…")

{:ok, me} = ClickAmbassador.Me.get(client)
IO.inspect({me.organization.name, me.scopes})

{:ok, draft} =
  ClickAmbassador.Campaigns.create(client, %{name: "Spring launch clips", type: "clipping", budget_cents: 50_000})

# Check that it could be published, without publishing.
{:ok, preview} = ClickAmbassador.Campaigns.publish(client, draft.id, %{}, dry_run: true)

client
|> ClickAmbassador.Campaigns.list_all(%{status: "active"})
|> Enum.each(&IO.puts("#{&1.name} #{&1.spend_cents} #{&1.currency}"))
```

### As a creator

```elixir
client = ClickAmbassador.new()   # or ClickAmbassador.new(api_key: "ca_cre_…")

balance = ClickAmbassador.Creator.Balance.get!(client)
IO.puts("Available: #{balance.available_cents} cents")

{:ok, open} = ClickAmbassador.Marketplace.Campaigns.search(client, %{type: "clipping", available_only: true})

client
|> ClickAmbassador.Creator.Campaigns.list_all()
|> Enum.each(&IO.puts("#{&1.campaign.name} #{&1.participation.status}"))
```

### Without a token: the public marketplace

```elixir
client = ClickAmbassador.new()
{:ok, campaigns} = ClickAmbassador.Public.Campaigns.list(client)
{:ok, creator} = ClickAmbassador.Public.Creators.get(client, "somecreator")
```

Runnable versions are in [`examples/`](examples): `mix run examples/public.exs`, `mix run examples/business.exs`,
`mix run examples/creator.exs`.

## How the surface is shaped

Operation ids map one to one to functions: `campaigns.program.check` is `ClickAmbassador.Campaigns.Program.check/4`,
`creator.publications.submit` is `ClickAmbassador.Creator.Publications.submit/3`. Every function takes the client,
the path parameters, one `params` map (query parameters and body fields together) and options. Its documentation lists
the parameters and names the operation id, scope and flags.

Parameters with atom keys are sent in the API's camelCase at any depth (`budget_cents:` becomes `budgetCents`); string
keys are sent exactly as written, which is what free-form maps keyed by your own data need. Responses are structs
under `ClickAmbassador.Models` with snake_case fields and `DateTime` values.

Any operation can also be called by id with one flat map of parameters, which is what the
[operations index](https://clickambassador.com/api/v1/operations) describes:

```elixir
{:ok, body} = ClickAmbassador.request(client, "campaigns.update", %{id: "…", name: "New name"})

{:ok, response} =
  ClickAmbassador.raw_request(client, "analytics.organization.get", %{report: "financial"},
    headers: [{"accept", "text/csv"}])
csv = response.body
```

`ClickAmbassador.operations/0` is the generated table of every operation (method, path, audience, scopes, flags).

## Authentication

| Setting | Option of `ClickAmbassador.new/1` | Environment variable | Default |
| --- | --- | --- | --- |
| Token | `:api_key` | `CLICKAMBASSADOR_API_KEY` | none (public reads only) |
| Base URL | `:base_url` | `CLICKAMBASSADOR_BASE_URL` | `https://clickambassador.com` |
| Timeout per attempt | `:timeout` | | 30000 ms |
| Retries | `:max_retries` | | 2 |
| Req options | `:req_options` | | `[]` |

The option wins over the environment. The call option `api_key:` uses another token for one call (for example a
campaign's conversion secret with `conversions.report`). Requests are sent with
`User-Agent: clickambassador-elixir/<version>`.

## Errors

```elixir
case ClickAmbassador.Campaigns.publish(client, id) do
  {:ok, campaign} -> campaign
  {:error, %ClickAmbassador.Error{code: :invalid, details: details}} -> details    # [%{path:, message:}]
  {:error, %ClickAmbassador.Error{code: :conflict, message: message}} -> message   # the state machine refused
  {:error, %ClickAmbassador.Error{code: :rate_limited, retry_after: seconds}} -> seconds
  {:error, %ClickAmbassador.Error{} = e} -> {e.status, e.code, e.message, e.request_id}
end
```

The bang variants (`publish!/4`) return the value or raise the same struct.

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
| `:connection`, `:decoding` | none | Raised locally: no answer arrived, or the answer did not have the expected shape |

## Pagination

A list function returns one page (`%ClickAmbassador.Page{data: [...], pagination: %ClickAmbassador.PageInfo{}}`). Its
`_all` twin returns a lazy `Stream` that fetches page after page as it is consumed, for all three pagination shapes of
the API, and raises `ClickAmbassador.Error` when a page fails:

```elixir
{:ok, first} = ClickAmbassador.Publications.list(client, %{campaign_id: id, limit: 50})
first.pagination.total

client |> ClickAmbassador.Publications.list_all(%{campaign_id: id}) |> Stream.take(200) |> Enum.to_list()
```

## Idempotency and retries

Every mutating call carries an `Idempotency-Key`: the one you pass as `idempotency_key:`, otherwise a fresh UUID. The
API replays the first result for 24 hours when the same key arrives again, and answers `:conflict` when the key arrives
with a different request.

A call is retried (twice by default, exponential backoff with jitter, `Retry-After` honoured) on 429, on 5xx except
501, and on network errors, and only when repeating is safe: a read, or a call carrying an Idempotency-Key. Retries of
one call reuse its key. Operations that return a secret once (`tokens.create`) are not replayed by the API: a retry
after a lost answer ends in `:conflict`.

## Dry run

Operations that support it accept `dry_run: true` in the options: the API validates and answers as the real call would
(status 200, `X-Dry-Run: true`) and changes nothing. `ClickAmbassador.operations()[id].supports_dry_run` tells which;
asking for a dry run of any other operation is answered `:invalid`, never run for real.

## Money safety

- Amounts are integer cents next to a currency. This library never converts them to floats.
- Operations that move money (`campaigns.fund`, `orders.pay`, `creator.payouts.request`, …;
  `ClickAmbassador.operations()[id].moves_money`) need the `money:write` scope in addition to their own, and count
  against the token's optional daily spending cap. Give an agent a token with a cap, and try the call with
  `dry_run: true` first where the operation supports it.
- Pass your own `idempotency_key:` for a payment you may repeat from your side (for example after a crash), so the
  second attempt cannot pay twice.

## Versioning

The library follows semantic versioning; `ClickAmbassador.version/0` is its version and `ClickAmbassador.api_version/0`
the API document version it was generated from. The API adds and does not rename, so enumerated values stay strings
(the allowed values are in each field's documentation) and unknown response fields are ignored: a newer API does not
break an older library.

## Development

```sh
mix deps.get
python3 scripts/generate.py   # regenerate lib/clickambassador/generated and the test fixtures from openapi/openapi.json
mix format && mix credo && mix dialyzer
mix test                      # the offline tests call every operation against a fixture derived from the API document
```

Hand-written code (transport, retries, errors, pagination) is in `lib/clickambassador.ex` and `lib/clickambassador/*.ex`;
everything under `lib/clickambassador/generated/` is rewritten by the generator. The `Sync spec` workflow fetches the
live API document every day and opens a pull request when it changed.

### Releasing

Set `@version` in `mix.exs`, add a CHANGELOG entry, then push a `v<version>` tag. The `Release` workflow builds the Hex
package tarball, attests its build provenance and attaches it to a GitHub Release. Verify a downloaded tarball with:

```sh
gh attestation verify clickambassador-0.1.2.tar --repo clickambassador/clickambassador-elixir
```

Publishing to hex.pm is off until the owner sets it up, once:

1. Create a hex.pm account for Click Ambassador (ideally a Hex organization or a shared owner account; contact address
   support@clickambassador.com).
2. Create an API key that may publish: `mix hex.user key generate --key-name github-actions --permission api:write`.
3. Add it to this repository as the Actions secret `HEX_API_KEY` (Settings > Secrets and variables > Actions).

From then on every `v*` tag is published by the workflow (`mix hex.publish --yes`, package and documentation). To
publish 0.1.2 after adding the secret, run `mix hex.publish` from a checkout of the `v0.1.2` tag.

## Links

- Developer guide: https://clickambassador.com/developers
- API reference: https://clickambassador.com/developers/api
- OpenAPI document: https://clickambassador.com/api/v1/openapi.json
- For agents: https://clickambassador.com/llms.txt and the MCP server at `https://clickambassador.com/api/mcp`
- Security: [SECURITY.md](SECURITY.md) · License: [MIT](LICENSE)
