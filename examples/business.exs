# Acting as a business: an organization token (ca_org_…) in CLICKAMBASSADOR_API_KEY.
#   CLICKAMBASSADOR_API_KEY=ca_org_... mix run examples/business.exs
# Creates a draft campaign and checks, as a dry run, whether it could be published. Moves no money.
alias ClickAmbassador.{Campaigns, Error, Me}

client = ClickAmbassador.new()

with {:ok, me} <- Me.get(client),
     IO.puts("Token acts in #{me.organization.name} as #{me.organization.role}; scopes: #{inspect(me.scopes)}"),
     # Money is integer cents next to a currency.
     :ok <-
       client
       |> Campaigns.list_all(%{status: "active"})
       |> Enum.each(&IO.puts("- #{&1.name}: spent #{&1.spend_cents} of #{&1.budget_cents} #{&1.currency} cents")),
     {:ok, draft} <- Campaigns.create(client, %{name: "Spring launch clips", type: "clipping", budget_cents: 50_000}),
     IO.puts("Created draft #{draft.id}"),
     # dry_run: validates and answers as the real call would, changing nothing.
     {:ok, preview} <- Campaigns.publish(client, draft.id, %{}, dry_run: true) do
  IO.puts("A real publish would leave it #{preview.status}")
else
  # code, status, message, field details and the request id when the API sent one.
  {:error, %Error{} = error} -> IO.puts("Failed: #{Exception.message(error)}")
end
