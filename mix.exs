defmodule ClickAmbassador.MixProject do
  use Mix.Project

  @version "0.1.2"
  @source_url "https://github.com/clickambassador/clickambassador-elixir"

  def project do
    [
      app: :clickambassador,
      version: @version,
      elixir: "~> 1.15",
      elixirc_paths: elixirc_paths(Mix.env()),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description:
        "Official Elixir client for the Click Ambassador API: every business and creator operation, " <>
          "with typed structs, retries, idempotency keys, pagination and dry runs.",
      package: package(),
      name: "ClickAmbassador",
      source_url: @source_url,
      homepage_url: "https://clickambassador.com/developers",
      docs: [main: "readme", extras: ["README.md", "CHANGELOG.md"], source_ref: "v#{@version}"],
      dialyzer: [plt_local_path: "priv/plts", plt_core_path: "priv/plts", plt_add_apps: [:ex_unit]]
    ]
  end

  def application do
    [extra_applications: [:logger]]
  end

  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    [
      {:req, "~> 0.5"},
      {:jason, "~> 1.4"},
      {:plug, "~> 1.15", only: :test},
      {:credo, "~> 1.7", only: [:dev, :test], runtime: false},
      {:dialyxir, "~> 1.4", only: [:dev, :test], runtime: false},
      {:ex_doc, "~> 0.34", only: :dev, runtime: false}
    ]
  end

  defp package do
    [
      name: "clickambassador",
      licenses: ["MIT"],
      maintainers: ["Click Ambassador"],
      files: ~w(lib mix.exs .formatter.exs README.md CHANGELOG.md LICENSE openapi/openapi.json),
      links: %{
        "GitHub" => @source_url,
        "Developer guide" => "https://clickambassador.com/developers",
        "API reference" => "https://clickambassador.com/developers/api",
        "Changelog" => "#{@source_url}/blob/main/CHANGELOG.md"
      }
    ]
  end
end
