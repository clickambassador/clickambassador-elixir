# The public marketplace reads need no token.
#   mix run examples/public.exs
client = ClickAmbassador.new()

{:ok, page} = ClickAmbassador.Public.Campaigns.list(client)
IO.puts("Open campaigns on the first page: #{length(page.data)}")

for campaign <- Enum.take(page.data, 5) do
  IO.puts("- #{campaign.name} by #{campaign.org_name} [#{campaign.type}] on #{Enum.join(campaign.platforms, ", ")}")
end

industries = ClickAmbassador.Public.Industries.list!(client)
IO.puts("Industries: #{industries |> Enum.take(8) |> Enum.join(", ")}")

operations = ClickAmbassador.Operations.list!(client)

IO.puts(
  "The API has #{length(operations)} operations; this library was generated from version #{ClickAmbassador.api_version()}."
)
