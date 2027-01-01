defmodule Letflow.Definitions.SolutionPackVersionCheckTest do
  @moduledoc """
  REQ-573 part 2 (decision 0069 D1/D7), context level: `SolutionPack.check_target_version/3`
  and its call in `apply_pack_update/6`. Router-level cases are in
  `test/letflow/routers/solution_packs_version_test.exs`.

  T-5666 (after-merge review T-5649, finding F-562-2): a successful apply records the applied
  version in the tenant's ACTIVE install row, so the next comparison is against the version the
  tenant last applied and not against the install-time one. The apply locks that row and checks
  the target against the locked row inside its transaction (V11).

  Installs are inserted directly (global table, no FK from the base/resolution tables).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.PackUpdateResolution
  alias Letflow.Definitions.SolutionPack
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Repo
  alias Letflow.TenantFixture

  @type_name "process_definition"

  defp unique(prefix),
    do: prefix <> "-" <> to_string(System.unique_integer([:positive, :monotonic]))

  defp new_tenant!(slug) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: slug)
    tenant_id = tenant.tenant_id

    on_exit(fn ->
      Repo.delete_all(from(r in PackUpdateResolution, where: r.tenant_id == ^tenant_id))
      Repo.delete_all(from(b in SolutionPackArtefactBase, where: b.tenant_id == ^tenant_id))
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^tenant_id))
    end)

    tenant
  end

  defp insert_install!(tenant_id, pack_id, version, status \\ :active) do
    install =
      %SolutionPackInstall{}
      |> SolutionPackInstall.insert_changeset(%{
        tenant_id: tenant_id,
        pack_id: pack_id,
        installed_version: version,
        installed_at: DateTime.truncate(DateTime.utc_now(), :microsecond)
      })
      |> Repo.insert!()

    if status == :active do
      install
    else
      Repo.update_all(from(i in SolutionPackInstall, where: i.id == ^install.id),
        set: [status: status, uninstalled_at: DateTime.truncate(DateTime.utc_now(), :microsecond)]
      )

      Repo.get!(SolutionPackInstall, install.id)
    end
  end

  defp insert_base!(tenant_id, pack_id, artefact_id, content) do
    %SolutionPackArtefactBase{}
    |> SolutionPackArtefactBase.upsert_changeset(%{
      tenant_id: tenant_id,
      pack_id: pack_id,
      artefact_type: @type_name,
      artefact_id: artefact_id,
      base_version: "1.0.0",
      base_content: content,
      captured_at: DateTime.truncate(DateTime.utc_now(), :microsecond)
    })
    |> Repo.insert!()
  end

  # One clean-update artefact (theirs == base, incoming differs) plus one conflict.
  defp fixture!(tenant_id, pack_id) do
    clean = Ecto.UUID.generate()
    conflict = Ecto.UUID.generate()
    insert_base!(tenant_id, pack_id, clean, "base-clean")
    insert_base!(tenant_id, pack_id, conflict, "base-conflict")

    art = fn id, content ->
      %{artefact_type: @type_name, artefact_id: id, content: content}
    end

    %{
      theirs: [art.(clean, "base-clean"), art.(conflict, "theirs-conflict")],
      incoming: [art.(clean, "incoming-clean"), art.(conflict, "incoming-conflict")],
      resolutions: [
        %{
          artefact_type: @type_name,
          artefact_id: conflict,
          resolution: :keep_local,
          resolved_content: nil
        }
      ]
    }
  end

  defp apply!(tenant, pack_id, target, fx) do
    SolutionPack.apply_pack_update(
      pack_id,
      target,
      fx.theirs,
      fx.incoming,
      fx.resolutions,
      prefix: tenant.schema_name,
      actor_id: Ecto.UUID.generate()
    )
  end

  defp snapshot(tenant_id) do
    {Repo.all(from(r in PackUpdateResolution, where: r.tenant_id == ^tenant_id, order_by: r.id)),
     Repo.all(
       from(b in SolutionPackArtefactBase, where: b.tenant_id == ^tenant_id, order_by: b.id)
     ),
     Repo.all(from(i in SolutionPackInstall, where: i.tenant_id == ^tenant_id, order_by: i.id))}
  end

  test "V1: downgrade 1.9.0 against installed 2.0.0 is refused and writes nothing" do
    tenant = new_tenant!("req573-v1")
    pack_id = unique("req573-v1-pack")
    insert_install!(tenant.tenant_id, pack_id, "2.0.0")
    fx = fixture!(tenant.tenant_id, pack_id)
    before = snapshot(tenant.tenant_id)

    assert {:error, :version_downgrade} =
             SolutionPack.check_target_version(tenant.tenant_id, pack_id, "1.9.0")

    assert {:error, :version_downgrade} = apply!(tenant, pack_id, "1.9.0", fx)
    assert snapshot(tenant.tenant_id) == before
  end

  test "V3: equal target 2.0.0 is refused as version_not_newer and writes nothing" do
    tenant = new_tenant!("req573-v3")
    pack_id = unique("req573-v3-pack")
    insert_install!(tenant.tenant_id, pack_id, "2.0.0")
    fx = fixture!(tenant.tenant_id, pack_id)
    before = snapshot(tenant.tenant_id)

    assert {:error, :version_not_newer} =
             SolutionPack.check_target_version(tenant.tenant_id, pack_id, "2.0.0")

    assert {:error, :version_not_newer} = apply!(tenant, pack_id, "2.0.0", fx)
    assert snapshot(tenant.tenant_id) == before
  end

  test "V5: 2.0.1 and 10.0.0 pass against 2.0.0 (numeric comparison)" do
    tenant = new_tenant!("req573-v5")
    pack_id = unique("req573-v5-pack")
    insert_install!(tenant.tenant_id, pack_id, "2.0.0")
    fx = fixture!(tenant.tenant_id, pack_id)

    for target <- ["2.0.1", "10.0.0"] do
      assert :ok = SolutionPack.check_target_version(tenant.tenant_id, pack_id, target)
    end

    assert {:ok, _} = apply!(tenant, pack_id, "2.0.1", fx)
    assert {:ok, _} = apply!(tenant, pack_id, "10.0.0", fx)
  end

  test "V6: non-semver installed or target gives no check and leaves installed_version alone" do
    tenant = new_tenant!("req573-v6")
    legacy = unique("req573-v6-legacy")
    semver = unique("req573-v6-semver")
    insert_install!(tenant.tenant_id, legacy, "legacy-2024")
    insert_install!(tenant.tenant_id, semver, "2.0.0")
    fx_legacy = fixture!(tenant.tenant_id, legacy)
    fx_semver = fixture!(tenant.tenant_id, semver)

    versions = fn ->
      Repo.all(
        from(i in SolutionPackInstall,
          where: i.tenant_id == ^tenant.tenant_id,
          order_by: i.pack_id,
          select: {i.pack_id, i.installed_version}
        )
      )
    end

    before = versions.()

    assert :ok = SolutionPack.check_target_version(tenant.tenant_id, legacy, "2.0.0")
    assert :ok = SolutionPack.check_target_version(tenant.tenant_id, semver, "next")
    assert {:ok, _} = apply!(tenant, legacy, "2.0.0", fx_legacy)
    assert {:ok, _} = apply!(tenant, semver, "next", fx_semver)
    assert versions.() == before
  end

  test "V7: no active install (never installed, or uninstalled) is not checked" do
    tenant = new_tenant!("req573-v7")
    never = unique("req573-v7-never")
    gone = unique("req573-v7-gone")
    insert_install!(tenant.tenant_id, gone, "5.0.0", :uninstalled)
    fx = fixture!(tenant.tenant_id, never)

    for pack <- [never, gone], target <- ["2.0.0", "next"] do
      assert :ok = SolutionPack.check_target_version(tenant.tenant_id, pack, target)
    end

    assert {:ok, _} = apply!(tenant, never, "next", fx)
    assert {:ok, _} = apply!(tenant, never, "1.0.0", fx)
  end

  test "V8: apply 1.0.0 -> 2.0.0 records 2.0.0 and a second 2.0.0 is refused as version_not_newer" do
    tenant = new_tenant!("req573-v8")
    pack_id = unique("req573-v8-pack")
    insert_install!(tenant.tenant_id, pack_id, "1.0.0")
    fx = fixture!(tenant.tenant_id, pack_id)

    assert {:ok, _} = apply!(tenant, pack_id, "2.0.0", fx)

    assert Repo.one(
             from(i in SolutionPackInstall,
               where: i.tenant_id == ^tenant.tenant_id and i.pack_id == ^pack_id,
               select: i.installed_version
             )
           ) == "2.0.0"

    assert {:error, :version_not_newer} =
             SolutionPack.check_target_version(tenant.tenant_id, pack_id, "2.0.0")

    assert {:error, :version_not_newer} = apply!(tenant, pack_id, "2.0.0", fx)
  end

  test "V10: after an update to 2.0.0 a target of 1.5.0 is refused as version_downgrade" do
    tenant = new_tenant!("req573-v10")
    pack_id = unique("req573-v10-pack")
    insert_install!(tenant.tenant_id, pack_id, "1.0.0")
    fx = fixture!(tenant.tenant_id, pack_id)

    assert {:ok, _} = apply!(tenant, pack_id, "2.0.0", fx)

    assert {:error, :version_downgrade} =
             SolutionPack.check_target_version(tenant.tenant_id, pack_id, "1.5.0")

    assert {:error, :version_downgrade} = apply!(tenant, pack_id, "1.5.0", fx)

    # The refused apply writes nothing: the recorded version stays at the applied one.
    assert Repo.one(
             from(i in SolutionPackInstall,
               where: i.tenant_id == ^tenant.tenant_id and i.pack_id == ^pack_id,
               select: i.installed_version
             )
           ) == "2.0.0"
  end

  # T-5666: the lock and the re-check inside the apply's transaction, proven
  # separately.
  #
  # Two applies of the same target run at the same time. The first one is
  # paused at its own `SELECT ... FOR UPDATE` on the install row, so it holds
  # the row lock while it has not committed; the second one then runs, passes
  # its pre-transaction check (the recorded version is still the old one, the
  # first has not committed) and blocks on the same row lock.
  #
  # The lock is proven by ABSENCE: the second apply's row-lock query does not
  # complete while the first one holds the row. The re-check is proven by the
  # refusal: the second apply is refused with the version the first one
  # recorded. Without the in-transaction re-check both applies would succeed;
  # without the lock the second apply would not block at all.
  @install_lock_event [:letflow, :repo, :query]

  defp attach_install_lock_watch(handler_id, paused_pid, tracked_pids, test_pid) do
    :telemetry.attach(
      handler_id,
      @install_lock_event,
      fn _event, _measurements, metadata, _config ->
        if install_lock_query?(metadata) and MapSet.member?(tracked_pids, self()) do
          count = Process.get(:t5666_install_lock_count, 0) + 1
          Process.put(:t5666_install_lock_count, count)
          send(test_pid, {:t5666_install_lock, self(), count})

          if self() == paused_pid and count == 1 do
            send(test_pid, {:t5666_paused, self()})

            receive do
              :t5666_go -> :ok
            end
          end
        end
      end,
      nil
    )
  end

  # The `SELECT ... FOR UPDATE` on the install row. The plain SELECT of the
  # pre-check and the UPDATE that records the version are both excluded: only
  # the row lock carries "FOR UPDATE".
  defp install_lock_query?(metadata) do
    query = metadata[:query]

    is_binary(query) and String.contains?(query, "FOR UPDATE") and
      String.contains?(query, "solution_pack_installs")
  end

  test "V11: two concurrent applies of the same target serialize on the install row: one applies, the other is refused" do
    tenant = new_tenant!("req573-v11")
    pack_id = unique("req573-v11-pack")
    insert_install!(tenant.tenant_id, pack_id, "1.0.0")
    fx = fixture!(tenant.tenant_id, pack_id)

    test_pid = self()

    task1 =
      Task.async(fn ->
        send(test_pid, {:v11_started, :task1, self()})

        receive do
          :v11_run -> :ok
        end

        apply!(tenant, pack_id, "2.0.0", fx)
      end)

    task2 =
      Task.async(fn ->
        send(test_pid, {:v11_started, :task2, self()})

        receive do
          :v11_run -> :ok
        end

        apply!(tenant, pack_id, "2.0.0", fx)
      end)

    assert_receive {:v11_started, :task1, task1_pid}, 5_000
    assert_receive {:v11_started, :task2, task2_pid}, 5_000

    handler_id = "t5666-install-lock-#{System.unique_integer([:positive, :monotonic])}"
    on_exit(fn -> :telemetry.detach(handler_id) end)

    :ok =
      attach_install_lock_watch(
        handler_id,
        task1_pid,
        MapSet.new([task1_pid, task2_pid]),
        test_pid
      )

    # Task 1 runs to its row lock and is paused there, holding the lock.
    send(task1_pid, :v11_run)
    assert_receive {:t5666_paused, ^task1_pid}, 5_000

    # Task 2 runs: its pre-transaction check passes (the recorded version is
    # still 1.0.0, task 1 has not committed) and its own row lock blocks.
    send(task2_pid, :v11_run)

    refute_receive {:t5666_install_lock, ^task2_pid, 1},
                   1_500,
                   "the second apply completed its install-row lock while the first one still " <>
                     "held it -- the two applies did not serialize on the row lock"

    # Task 1 commits: it records 2.0.0 and releases the row lock.
    send(task1_pid, :t5666_go)

    assert_receive {:t5666_install_lock, ^task2_pid, 1},
                   10_000,
                   "the second apply never completed its install-row lock after the first one " <>
                     "committed and released it"

    [result1, result2] = Task.await_many([task1, task2], 15_000)

    assert {:ok, _} = result1
    assert {:error, :version_not_newer} = result2

    # The recorded version is the one the first apply recorded; the refused
    # apply wrote nothing.
    assert Repo.one(
             from(i in SolutionPackInstall,
               where: i.tenant_id == ^tenant.tenant_id and i.pack_id == ^pack_id,
               select: i.installed_version
             )
           ) == "2.0.0"
  end

  test "V9: INV-1/INV-10 lookup is by the caller's own tenant_id, not another tenant's install" do
    tenant_a = new_tenant!("req573-v9a")
    tenant_b = new_tenant!("req573-v9b")
    pack_id = unique("req573-v9-pack")
    insert_install!(tenant_a.tenant_id, pack_id, "5.0.0")
    fx_a = fixture!(tenant_a.tenant_id, pack_id)
    fx_b = fixture!(tenant_b.tenant_id, pack_id)
    a_before = snapshot(tenant_a.tenant_id)

    assert :ok = SolutionPack.check_target_version(tenant_b.tenant_id, pack_id, "2.0.0")

    assert {:error, :version_downgrade} =
             SolutionPack.check_target_version(tenant_a.tenant_id, pack_id, "2.0.0")

    assert {:ok, _} = apply!(tenant_b, pack_id, "2.0.0", fx_b)

    insert_install!(tenant_b.tenant_id, pack_id, "3.0.0")
    assert {:error, :version_downgrade} = apply!(tenant_b, pack_id, "2.0.0", fx_b)
    assert {:error, :version_downgrade} = apply!(tenant_a, pack_id, "2.0.0", fx_a)
    assert snapshot(tenant_a.tenant_id) == a_before
  end
end
