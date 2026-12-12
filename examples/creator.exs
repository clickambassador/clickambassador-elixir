# Acting as a creator: a personal token (ca_cre_…) in CLICKAMBASSADOR_API_KEY.
#   CLICKAMBASSADOR_API_KEY=ca_cre_... mix run examples/creator.exs
# Reads only: who the token is, the balance, joined campaigns and a marketplace search.
alias ClickAmbassador.{Creator, Error, Marketplace, Me}

client = ClickAmbassador.new()

try do
  me = Me.get!(client)
  IO.puts("Token acts as @#{me.creator.username}")

  balance = Creator.Balance.get!(client)
  IO.puts("Available: #{balance.available_cents} cents (payout minimum #{balance.min_payout_cents} cents)")

  client
  |> Creator.Campaigns.list_all()
  |> Enum.each(&IO.puts("- #{&1.group}: #{&1.campaign.name} (#{&1.participation.status})"))

  found = Marketplace.Campaigns.search!(client, %{type: "clipping", available_only: true, limit: 5})
  Enum.each(found.data, &IO.puts("- open: #{&1.name} by #{&1.org_name}"))
rescue
  error in Error -> IO.puts("Failed: #{Exception.message(error)}")
end
