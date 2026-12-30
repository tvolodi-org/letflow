defmodule Letflow.LoginDiscovery.EnablementRunbookTest do
  @moduledoc """
  REQ-444 criterion 3 (spec `test/specs/REQ-444.md`): every runbook the enablement runbook cites
  exists, it names the gate's variables, and it holds and prints no secret.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @enablement "docs/runbooks/login-directory-enablement.md"
  @hex64 ~r/(?<![0-9A-Fa-f])[0-9A-Fa-f]{64}(?![0-9A-Fa-f])/
  @printer ~r/\b(echo|printenv|cat|type|Get-Content|Write-Host)\b/

  describe "the enablement runbook" do
    setup do
      {:ok, text: File.read!(@enablement)}
    end

    test "every runbook it cites exists", %{text: text} do
      paths = Regex.scan(~r/docs\/runbooks\/[a-z0-9.-]+\.md/, text) |> Enum.map(&hd/1)

      assert paths != []
      assert Enum.reject(paths, &File.regular?/1) == []
    end

    test "names the gate's variables", %{text: text} do
      for name <- [
            "LETFLOW_LOGIN_DIRECTORY_LEGAL_CONFIRMATION",
            "LETFLOW_MAIL_ADAPTER",
            "LETFLOW_TRUSTED_PROXIES",
            "LETFLOW_LOGIN_DISCOVERY_ENABLED",
            "VITE_EMAIL_FIRST_LOGIN"
          ] do
        assert text =~ name, "runbook does not mention #{name}"
      end
    end

    test "contains no 64-hex string (no secret value); the regex can fail", %{text: text} do
      refute text =~ @hex64
      assert String.duplicate("a1", 32) =~ @hex64
      assert String.upcase(String.duplicate("a1", 32)) =~ @hex64
      refute String.duplicate("a1", 31) <> "a" =~ @hex64
    end

    test "no line pairs a printing command with a secret variable or expands one", %{text: text} do
      for line <- String.split(text, ~r/\r?\n/) do
        refute line =~ @printer and line =~ ~r/PEPPER|SECRET|PASSWORD|MASTER_KEY|CONFIRMATION/,
               "runbook line prints a secret: #{line}"

        refute line =~ ~r/\$\{?LETFLOW_[A-Z_]*(PEPPER|SECRET|PASSWORD|MASTER_KEY|CONFIRMATION)/,
               "runbook line expands a secret variable: #{line}"

        refute line =~ ~r/\$env:LETFLOW_[A-Z_]*(PEPPER|SECRET|PASSWORD|MASTER_KEY|CONFIRMATION)/i
      end
    end
  end
end
