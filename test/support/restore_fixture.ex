defmodule Letflow.RestoreFixture do
  @moduledoc """
  T-3443 -- the scratch environment of the restore scripts: a THROWAWAY postgres container with a
  scratch database that carries a FIXTURE tenant (`tenant_a`); no real tenant is touched.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  @dir Path.expand("../../scripts/backup", __DIR__)
  @tenant "tenant_a"
  @tid "11111111-2222-3333-4444-555555555555"
  # a value that must never leave the database: the restore's own errors carry row values
  @canary "canary-9f3a@example.invalid"
  @docker_run ~w|run -d --rm --cpus=1 --memory=1g --pids-limit=512 -e POSTGRES_PASSWORD=rot_scratch_only postgres:16|
  @ready ~s|for i in $(seq 60); do docker exec "$1" pg_isready -q && exit 0; sleep 1; done; exit 1|

  def tenant, do: @tenant
  def tid, do: @tid
  def canary, do: @canary

  def script(name), do: Path.join(@dir, name)

  @fixture_sql """
  create table tenants(id uuid primary key, slug text);
  create table tenant_schemas(tenant_id uuid, schema_name text, paused_at timestamptz,
                               outbound_held_at timestamptz);
  create table tenant_lifecycles(tenant_id uuid primary key, lifecycle text, purged_at timestamptz);
  insert into tenants values ('#{@tid}', 'fixture-tenant');
  insert into tenant_schemas values ('#{@tid}', '#{@tenant}', null, null);
  create schema #{@tenant};
  create table #{@tenant}.events(id int, email text);
  insert into #{@tenant}.events values (1, '#{@canary}'), (2, '#{@canary}');
  """

  def start! do
    {cid, 0} = System.cmd("docker", @docker_run, stderr_to_stdout: true)
    cid = String.trim(cid)
    on_exit(fn -> System.cmd("docker", ["rm", "-f", cid], stderr_to_stdout: true) end)

    {out, code} = System.cmd("bash", ["-c", @ready, "_", cid], stderr_to_stdout: true)
    unless code == 0, do: raise("the scratch postgres container did not become ready: #{out}")
    cid
  end

  def scratch!(cid) do
    n = System.unique_integer([:positive])
    part = System.get_env("MIX_TEST_PARTITION") || "0"
    db = "rot_#{part}_#{n}"
    psql!(cid, "postgres", "CREATE DATABASE #{db}")
    psql!(cid, db, @fixture_sql)
    db
  end

  def env!(cid, db, root) do
    [
      {"BACKUP_ENV", "scratch"},
      {"BACKUP_ROOT", root},
      {"BACKUP_DATABASES", db},
      {"LETFLOW_DATABASE", db},
      {"PG_EXEC", "docker exec -i -e PGUSER=postgres #{cid}"},
      {"RESTORE_TARGET", "container"},
      {"RESTORE_HOST", "rot-scratch-container"},
      {"RESTORE_NONPROD_HOSTS", "rot-scratch-container"}
    ]
  end

  def psql!(cid, db, sql) do
    args = ["exec", "-i", "-e", "PGUSER=postgres", cid, "psql", "-X", "-At", "-d", db, "-c", sql]
    {out, 0} = System.cmd("docker", args, stderr_to_stdout: true)
    String.trim(out)
  end

  def dump!(env) do
    {_, 0} =
      System.cmd("bash", [script("backup.sh"), "dump"],
        env: env_of(env, [{"BACKUP_PRUNE", "0"}]),
        stderr_to_stdout: true
      )
  end

  def set_dir(root, db) do
    [stamp] =
      root |> Path.join("dump/#{db}") |> File.ls!() |> Enum.filter(&(&1 =~ ~r/^\d{8}T\d{6}Z$/))

    Path.join(root, "dump/#{db}/#{stamp}")
  end

  def env_of(env, extra) do
    env |> Enum.reverse() |> Map.new() |> Map.merge(Map.new(extra)) |> Map.to_list()
  end

  def run(script, env, args, extra \\ []) do
    System.cmd("bash", ["-c", ~s(exec "$@" 2>/dev/null), "_", script | args],
      env: env_of(env, extra),
      stderr_to_stdout: false
    )
  end
end
