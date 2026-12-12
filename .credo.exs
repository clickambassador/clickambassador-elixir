%{
  configs: [
    %{
      name: "default",
      strict: true,
      files: %{
        included: ["lib/", "test/", "examples/", "mix.exs"],
        # Written by scripts/generate.py.
        excluded: ["lib/clickambassador/generated/", "test/generated/"]
      }
    }
  ]
}
