defmodule Letflow.Modules.MesCore.TraceTest do
  @moduledoc """
  REQ-932 (MES M7), the module half: T5 the source scan of `Letflow.Modules.MesCore.Trace` (INV-1, INV-6,
  INV-7). The routes are proved in `trace_routes_test.exs`. No database.
  """

  use ExUnit.Case, async: true

  @source "lib/letflow/modules/mes_core/trace.ex"
  # the one statement that names the ledger tables lives in the ledger directory (T-SEC-3)
  @read "lib/letflow/ledger/trace_read.ex"

  # The code without its moduledoc and comments, so prose cannot trip the scan.
  defp code do
    [@source, @read]
    |> Enum.map_join("\n", &File.read!/1)
    |> String.replace(~r/@moduledoc """.*?"""/s, "")
    |> String.split("\n")
    |> Enum.reject(&String.match?(&1, ~r/^\s*#/))
    |> Enum.join("\n")
  end

  test "T5 trace.ex names no tenant id and builds no schema name as text" do
    code = code()
    refute code =~ ~r/tenant_id|tenant_slug|schema_name/
    # no interpolation into a string, no raw SQL, no string-built prefix
    refute code =~ ~r/Repo\.query|Ecto\.Adapters\.SQL|fragment\("[^"]*#\{/
    refute code =~ ~r/"[^"\n]*#\{[^}]*\}[^"\n]*"\s*(<>|\|>)|<>\s*prefix|prefix\s*<>/
    refute code =~ ~r/String\.to_atom|String\.to_existing_atom/
  end

  test "T5 the only prefix the module reads is the Authorized value's own or the caller's argument" do
    code = code()
    assert code =~ "Repo.all(prefix: a.prefix)"
    assert code =~ "ReadApi.lookup(prefix"
    # every statement is by the bound ledger id of the authorized value
    assert code =~ "e.ledger_id == ^a.ledger_id"
  end
end
