defmodule ClickAmbassador.LiveTest do
  # Runs examples/public.exs against the live API. These endpoints need no credentials and change nothing.
  # Skipped (reported as passed with a note) when the network is unreachable.
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO

  alias ClickAmbassador.{Error, Me, Public}

  defp online? do
    case Public.Industries.list(ClickAmbassador.new(api_key: "", max_retries: 0)) do
      {:error, %Error{code: :connection}} -> false
      _ -> true
    end
  end

  test "the public example runs against the live API" do
    if online?() do
      output = capture_io(fn -> Code.eval_file("examples/public.exs") end)
      assert output =~ "Open campaigns on the first page"
      assert output =~ ~r/The API has \d+ operations/
    else
      IO.puts("offline: skipped the live example")
    end
  end

  test "an invalid token answers the typed unauthorized error" do
    if online?() do
      client = ClickAmbassador.new(api_key: "ca_org_invalid", max_retries: 0)
      assert {:error, %Error{code: :unauthorized, status: 401}} = Me.get(client)
    end
  end
end
