defmodule Letflow.Scripts.RestoreGuardsTest do
  @moduledoc """
  T-3443 -- the guards of the live restore of ONE tenant schema (`scripts/backup/restore_guards.sh`,
  run by `scripts/backup/restore_preflight.sh`). Every case runs against a scratch database of a
  throwaway postgres container with a FIXTURE tenant: no real tenant and no shared database of
  the team is touched; a refusal comes before any destructive work.
  """

  use ExUnit.Case, async: false

  @moduletag :tmp_dir
  @moduletag timeout: 900_000

  alias Letflow.RestoreFixture, as: F

  import Bitwise

  @script F.script("restore_preflight.sh")
  @tenant F.tenant()

  setup do
    {:ok, container: F.start!()}
  end

  @cases [
    {"the platform tenant", 2, "platform_tenant_protected", :none,
     [env: [{"LETFLOW_PLATFORM_TENANT_ID", F.tid()}]]},
    {"the platform tenant, pin in upper case", 2, "platform_tenant_protected", :none,
     [env: [{"LETFLOW_PLATFORM_TENANT_ID", String.upcase(F.tid())}]]},
    {"no platform pin", 2, "platform_pin_invalid", :none,
     [env: [{"LETFLOW_PLATFORM_TENANT_ID", nil}]]},
    {"a malformed platform pin", 2, "platform_pin_invalid", :none,
     [env: [{"LETFLOW_PLATFORM_TENANT_ID", "platform"}]]},
    {"--tenant without a value", 2, nil, :none, [args: ["--tenant"]]},
    {"--set without a value", 2, nil, :none, [args: ["--set"]]},
    {"a purged tenant", 2, "tenant_purged", :purged, []},
    {"a name that is not in the registry", 1, "registry_row_missing", :no_registry, []},
    {"a set without the dump of the tenant", 3, "tenant_not_in_set", :none,
     [tenant: "tenant_zzz"]},
    {"a name that is not a tenant schema", 2, "tenant_invalid", :none, [tenant: "public"]},
    {"a dump of another schema", 3, "tenant_mismatch", :other_dump, []},
    {"a damaged dump", 4, "checksum_mismatch", :damaged, []},
    {"a tenant that stays unpaused", 1, "tenant_not_paused", :none,
     [args: ["--expect-quiesced"]]},
    {"a production host without the owner's word", 2, "production_confirmation_missing", :none,
     [prod: :refused]},
    {"a production host with the owner's word", 0, nil, :none, [prod: :accepted]},
    {"a set without a server version", 2, "pg_version_missing", :no_version, []},
    {"a set of another server version", 2, "pg_version_mismatch", :other_version, []}
  ]

  test "the guards refuse before the data of the tenant is touched", %{container: c, tmp_dir: tmp} do
    failures =
      Enum.reduce(@cases, [], fn {name, code, detail, mutation, opts}, acc ->
        case check(c, tmp, code, detail, mutation, opts) do
          :ok -> acc
          {:error, message} -> [{name, message} | acc]
        end
      end)

    assert failures == [], "the guards that did not refuse as expected: #{inspect(failures)}"
  end

  defp check(c, tmp, code, detail, mutation, opts) do
    db = F.scratch!(c)
    root = Path.join(tmp, "bk_#{System.unique_integer([:positive])}")
    env = F.env!(c, db, root)
    mutate(mutation, c, db)
    F.dump!(env)
    dir = F.set_dir(root, db)
    mutate_set(mutation, c, db, dir)

    args = ["--tenant", opts[:tenant] || @tenant, "--set", dir] ++ (opts[:args] || [])
    {out, rc} = F.run(@script, env, args, extra_env(opts, tmp))

    cond do
      rc != code ->
        {:error, "exit #{rc}, wanted #{code}: #{out}"}

      detail && not String.contains?(out, "detail=#{detail}") ->
        {:error, "no detail #{detail}: #{out}"}

      code == 0 && not String.contains?(out, "restore_preflight PASS") ->
        {:error, "no pass: #{out}"}

      true ->
        untouched(c, db, out)
    end
  end

  defp untouched(c, db, out) do
    events = F.psql!(c, db, "select count(*) from #{@tenant}.events")
    schemas = F.psql!(c, db, "select count(*) from pg_namespace where nspname = '#{@tenant}'")
    if events == "2" and schemas == "1", do: :ok, else: {:error, "the tenant changed: #{out}"}
  end

  defp extra_env(opts, tmp) do
    case opts[:prod] do
      nil -> opts[:env] || []
      :refused -> [{"BACKUP_ENV", "prod"}, {"RESTORE_HOST", "letflow-prod-db-1"}]
      :accepted -> prod_env(tmp)
    end
  end

  defp prod_env(tmp) do
    conf = Path.join(tmp, "owner.conf")
    File.write!(conf, "owner: restore #{@tenant} on 2026-12-01\n")
    File.chmod!(conf, 0o600)
    host = [{"BACKUP_ENV", "prod"}, {"RESTORE_HOST", "letflow-prod-db-1"}]
    host ++ [{"RESTORE_ENV_NAME", "prod-eu"}, {"RESTORE_PRODUCTION_CONFIRMATION", conf}]
  end

  defp mutate(:purged, c, db),
    do: F.psql!(c, db, "insert into public.tenant_lifecycles values ('#{F.tid()}', 'x', now())")

  defp mutate(_other, _c, _db), do: :ok

  defp mutate_set(:no_registry, c, db, _dir),
    do: F.psql!(c, db, "delete from public.tenant_schemas")

  defp mutate_set(:other_dump, _c, _db, dir), do: point_at_public(dir)
  defp mutate_set(:damaged, _c, _db, dir), do: damage_dump(dir)
  defp mutate_set(:no_version, _c, _db, dir), do: drop_pg_version(dir)
  defp mutate_set(:other_version, _c, _db, dir), do: set_pg_version(dir, "15")
  defp mutate_set(_other, _c, _db, _dir), do: :ok

  defp point_at_public(dir) do
    path = Path.join(dir, "manifest.tsv")
    [head | rows] = path |> File.read!() |> String.split("\n")

    [_s, file, bytes, sum | _] =
      Enum.find(rows, &String.starts_with?(&1, "public\t")) |> String.split("\t")

    row = ~r/^#{@tenant}\t\S+\t\d+\t\S+/
    rows = Enum.map(rows, &String.replace(&1, row, "#{@tenant}\t#{file}\t#{bytes}\t#{sum}"))
    File.write!(path, Enum.join([head | rows], "\n"))
  end

  defp damage_dump(dir) do
    file = Path.join(dir, "#{@tenant}.dump")
    bin = File.read!(file)
    mid = div(byte_size(bin), 2)
    <<a::binary-size(^mid), b, rest::binary>> = bin
    File.write!(file, <<a::binary, bxor(b, 1), rest::binary>>)
  end

  defp drop_pg_version(dir) do
    path = Path.join(dir, "manifest.txt")
    File.write!(path, path |> File.read!() |> String.replace(~r/^pg_version=.*\n/m, ""))
  end

  defp set_pg_version(dir, ver) do
    txt = Path.join(dir, "manifest.txt")

    File.write!(
      txt,
      txt |> File.read!() |> String.replace(~r/^pg_version=.*$/m, "pg_version=#{ver}")
    )

    tsv = Path.join(dir, "manifest.tsv")
    row = ~r/^(\S+\t\S+\t\d+\t\S+\t\S+\t\S+\t)\d+(\t)/
    File.write!(tsv, String.replace(File.read!(tsv), row, "\\1#{ver}\\2"))
  end
end
