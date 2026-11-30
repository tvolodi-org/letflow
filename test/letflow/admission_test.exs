defmodule Letflow.AdmissionTest do
  use ExUnit.Case, async: true

  # No Letflow.DataCase here deliberately: Letflow.Admission makes no Repo
  # call at all (see its moduledoc's "Supervision-tree placement" section),
  # so pulling in the sandboxed-connection test case would suggest a DB
  # dependency that does not exist. Every test starts its own isolated
  # instance under a unique `:name` (mirroring
  # Letflow.SandboxPool's own test-isolation convention) so tests run
  # `async: true` with no shared state.

  alias Letflow.Admission

  defp start_admission(opts) do
    n = System.unique_integer([:positive])
    name = Module.concat(__MODULE__, "Server#{n}")

    {:ok, pid} =
      start_supervised(%{
        id: {Admission, n},
        start: {Admission, :start_link, [Keyword.put(opts, :name, name)]}
      })

    {pid, name}
  end

  # AC1: try_acquire(:global) admits up to exactly (pool_size -
  # reserved_headroom), rejects beyond, both read from config, and the cap
  # changes with a pool_size override with no other code edit.
  describe "AC1: global cap = pool_size - reserved_headroom" do
    test "admits exactly pool_size - reserved_headroom concurrent :global admissions, then rejects" do
      {_pid, name} = start_admission(pool_size: 5, reserved_headroom: 2)

      # cap == 3
      assert {:ok, _ref1} = Admission.try_acquire(:global, name)
      assert {:ok, _ref2} = Admission.try_acquire(:global, name)
      assert {:ok, _ref3} = Admission.try_acquire(:global, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)
    end

    test "the computed cap changes when pool_size override changes, no other code edit" do
      {_pid, name_small} = start_admission(pool_size: 3, reserved_headroom: 2)
      # cap == 1
      assert {:ok, _ref} = Admission.try_acquire(:global, name_small)
      assert {:error, :capacity} = Admission.try_acquire(:global, name_small)

      {_pid2, name_big} = start_admission(pool_size: 10, reserved_headroom: 2)
      # cap == 8
      refs = for _ <- 1..8, do: Admission.try_acquire(:global, name_big) |> elem(1)
      assert length(refs) == 8
      assert {:error, :capacity} = Admission.try_acquire(:global, name_big)
    end

    test "reserved_headroom is also read from config, not hardcoded" do
      {_pid, name} = start_admission(pool_size: 10, reserved_headroom: 8)
      # cap == 2
      assert {:ok, _ref1} = Admission.try_acquire(:global, name)
      assert {:ok, _ref2} = Admission.try_acquire(:global, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)
    end
  end

  # AC2 (T-3472): one tenant's load never takes another ACTIVE tenant's floor.
  describe "AC2: an active tenant keeps its floor whatever another tenant holds" do
    test "tenant A filling the budget still leaves tenant B its floor" do
      # global cap 10, floor 2. B is active (admitted once, still held).
      {_pid, name} = start_admission(pool_size: 12, reserved_headroom: 2)

      {:ok, _b_ref0} = Admission.try_acquire({:tenant, "tenant_b"}, name)

      # B holds 1 and is one below its floor -> A may take 10 - 1 - 1 = 8
      assert length(hammer(name, "tenant_a")) == 8

      assert {:ok, _ref} = Admission.try_acquire({:tenant, "tenant_b"}, name)
    end
  end

  # AC3: a {:tenant, schema} acquisition that would pass the per-tenant gate
  # is still rejected once the GLOBAL cap is exhausted, even for a fresh
  # tenant with zero per-tenant usage of its own.
  describe "AC3: tenant acquisition also gated by the global cap" do
    test "a fresh tenant with zero usage is rejected once :global acquisitions alone exhaust the global cap" do
      {_pid, name} = start_admission(pool_size: 5, reserved_headroom: 2)
      # cap == 3

      assert {:ok, _} = Admission.try_acquire(:global, name)
      assert {:ok, _} = Admission.try_acquire(:global, name)
      assert {:ok, _} = Admission.try_acquire(:global, name)

      # fresh tenant, zero per-tenant usage of its own -- still rejected
      assert {:error, :capacity} = Admission.try_acquire({:tenant, "fresh_tenant"}, name)
    end
  end

  # AC4: release/1 frees exactly one unit of both the global AND (for a
  # {:tenant, _}) the per-tenant budget it was acquired against.
  describe "AC4: release frees exactly the budget(s) it was acquired against" do
    test "acquiring to capacity, releasing one, observes exactly one subsequent try_acquire succeeds (:global)" do
      {_pid, name} = start_admission(pool_size: 4, reserved_headroom: 2)
      # cap == 2
      {:ok, ref1} = Admission.try_acquire(:global, name)
      {:ok, _ref2} = Admission.try_acquire(:global, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)

      assert :ok = Admission.release(ref1, name)

      assert {:ok, _ref3} = Admission.try_acquire(:global, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)
    end

    test "releasing a {:tenant, _} ref frees both the global unit AND that tenant's own unit" do
      {_pid, name} = start_admission(pool_size: 4, reserved_headroom: 2)
      # cap == 2, 1 tenant tracked -> per-tenant cap == 2
      {:ok, tref} = Admission.try_acquire({:tenant, "t1"}, name)
      {:ok, _tref2} = Admission.try_acquire({:tenant, "t1"}, name)

      # global exhausted (2/2) and tenant exhausted (2/2)
      assert {:error, :capacity} = Admission.try_acquire({:tenant, "t1"}, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)

      assert :ok = Admission.release(tref, name)

      # exactly one further acquisition succeeds against EITHER budget
      assert {:ok, _} = Admission.try_acquire({:tenant, "t1"}, name)
      assert {:error, :capacity} = Admission.try_acquire({:tenant, "t1"}, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)
    end

    test "release/1 is idempotent on an unknown/already-released ref" do
      # cap == 1 (deliberately, not 2+) so the closing behavioral proof
      # below can distinguish "no-op releases freed nothing" from "a no-op
      # release phantom-freed a unit" with a single further acquisition.
      {_pid, name} = start_admission(pool_size: 3, reserved_headroom: 2)
      {:ok, ref} = Admission.try_acquire(:global, name)

      assert :ok = Admission.release(ref, name)
      state_after_real_release = :sys.get_state(name)

      # second release of the same ref is a documented no-op, not a raise --
      # and, critically, must NOT further decrement global_in_use. A buggy
      # {:release,...} clause that always decrements regardless of whether
      # the ref is still a live member of state.refs would return :ok here
      # too, so asserting only the return value (as this test used to)
      # cannot tell a correct no-op apart from a state-corrupting
      # double-release -- assert on the actual counter instead.
      assert :ok = Admission.release(ref, name)
      assert :sys.get_state(name).global_in_use == state_after_real_release.global_in_use

      # a hand-constructed, never-issued ref is also a no-op -- same
      # state-corruption concern: a forged ref must not free a phantom unit.
      forged = %Admission.Ref{id: make_ref(), pool: :global}
      assert :ok = Admission.release(forged, name)
      assert :sys.get_state(name).global_in_use == state_after_real_release.global_in_use

      # behavioral proof, independent of internal field names: the freed
      # unit from the one REAL release above is still the only extra
      # capacity available -- exactly one further :global acquisition
      # succeeds, and the next one after that is rejected. If either no-op
      # release above had phantom-freed a unit, a second acquisition here
      # would also succeed.
      assert {:ok, _} = Admission.try_acquire(:global, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)
    end
  end

  # T-3472: the per-tenant limit is WORK-CONSERVING. A tenant may use the
  # global cap minus what the others hold, minus the floor kept for every OTHER
  # active tenant that is below it. The old equal split
  # (div(cap, tracked tenants)) refused a lone page load while the node was idle.
  describe "T-3472: work-conserving per-tenant limit" do
    test "nine concurrent requests of one tenant are admitted while three tracked tenants are idle" do
      # cap 18, four tracked tenants: the QA numbers of the defect
      {_pid, name} = start_admission(pool_size: 20, reserved_headroom: 2)

      for schema <- ["t1", "t2", "t3"] do
        {:ok, ref} = Admission.try_acquire({:tenant, schema}, name)
        :ok = Admission.release(ref, name)
      end

      parent = self()

      pids =
        for _ <- 1..9 do
          spawn_link(fn ->
            send(parent, {:answer, self(), Admission.try_acquire({:tenant, "busy"}, name)})
            Process.sleep(:infinity)
          end)
        end

      answers =
        for pid <- pids do
          assert_receive {:answer, ^pid, answer}, 1_000
          answer
        end

      assert Enum.all?(answers, &match?({:ok, _}, &1)), inspect(answers)
      assert Admission.counters(name).tracked_tenants == 4

      Enum.each(pids, fn pid ->
        Process.unlink(pid)
        Process.exit(pid, :kill)
      end)
    end

    test "a lone active tenant takes the whole cap; with idle active tenants it leaves their floors" do
      {_pid, name} = start_admission(pool_size: 20, reserved_headroom: 2)
      assert length(hammer(name, "only")) == 18

      {_pid2, other} = start_admission(pool_size: 20, reserved_headroom: 2)

      for schema <- ["t1", "t2", "t3"] do
        {:ok, ref} = Admission.try_acquire({:tenant, schema}, other)
        :ok = Admission.release(ref, other)
      end

      # 18 - 3 idle active tenants * floor 2
      assert length(hammer(other, "busy")) == 12

      # and every one of them gets its floor at once
      for schema <- ["t1", "t2", "t3"] do
        assert {:ok, _} = Admission.try_acquire({:tenant, schema}, other)
        assert {:ok, _} = Admission.try_acquire({:tenant, schema}, other)
        assert {:error, :capacity} = Admission.try_acquire({:tenant, schema}, other)
      end

      assert Admission.usage(other) == %{in_use: 18, cap: 18}
    end

    test "a tracked tenant that is not active any more reserves nothing" do
      {_pid, name} =
        start_admission(pool_size: 12, reserved_headroom: 2, active_window_ms: 0)

      {:ok, ref} = Admission.try_acquire({:tenant, "gone_quiet"}, name)
      :ok = Admission.release(ref, name)

      assert length(hammer(name, "busy")) == 10
      assert %{tracked_tenants: 2, active_tenants: 1} = Admission.counters(name)
    end

    test "the floor is a setting: tenant_floor overrides the default of 2" do
      {_pid, name} = start_admission(pool_size: 12, reserved_headroom: 2, tenant_floor: 4)

      {:ok, ref} = Admission.try_acquire({:tenant, "idle"}, name)
      :ok = Admission.release(ref, name)

      assert length(hammer(name, "busy")) == 6
      assert Admission.counters(name).tenant_floor == 4

      {_pid2, default} = start_admission(pool_size: 12, reserved_headroom: 2)
      assert Admission.counters(default).tenant_floor == 2
    end

    # The floors never promise more than the cap: the guaranteed floor of an
    # active tenant is min(tenant_floor, div(cap, active tenants)), at least 1.
    test "10 active tenants, floor 4, cap 28: every one keeps at least 2, also beside a hog" do
      {name, tenants} = start_active(10)

      # 28 - 9 other tenants * 2
      assert length(hammer(name, hd(tenants))) == 10

      for schema <- tl(tenants), do: assert(length(hammer(name, schema)) == 2, schema)

      assert Admission.usage(name) == %{in_use: 28, cap: 28}
    end

    test "3 active tenants, floor 4, cap 28: the guaranteed floor stays 4" do
      {name, [hog | others]} = start_active(3)

      assert length(hammer(name, hog)) == 20
      for schema <- others, do: assert(length(hammer(name, schema)) == 4, schema)
    end

    test "1 active tenant, floor 4, cap 28: it may use all, nothing is reserved for nobody" do
      {name, [only]} = start_active(1)

      assert length(hammer(name, only)) == 28
    end

    test "for 1 to 28 active tenants the guaranteed floors add up to no more than the cap" do
      for count <- 1..28 do
        {name, [hog | others]} = start_active(count)
        guaranteed = min(4, div(28, count))
        assert guaranteed * count <= 28

        held = length(hammer(name, hog))
        assert held == 28 - guaranteed * (count - 1), "#{count} active"

        for schema <- others do
          assert length(hammer(name, schema)) == guaranteed, "#{count} active, #{schema}"
        end
      end
    end

    test "more active tenants than the cap: the floor stays 1 and the cap still wins" do
      {name, tenants} = start_active(5, pool_size: 5)

      held = Enum.map(tenants, &length(hammer(name, &1)))
      assert held == [1, 1, 1, 0, 0]
      assert Admission.usage(name) == %{in_use: 3, cap: 3}
    end

    test "global exhaustion refuses the next request, also one under its floor" do
      {_pid, name} = start_admission(pool_size: 5, reserved_headroom: 2)

      assert length(hammer(name, "a")) == 3
      assert {:error, :capacity} = Admission.try_acquire({:tenant, "b"}, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)
      assert Admission.usage(name) == %{in_use: 3, cap: 3}
    end

    test "global units held outside any tenant never eat into a reserved floor" do
      {_pid, name} = start_admission(pool_size: 12, reserved_headroom: 2)

      {:ok, ref} = Admission.try_acquire({:tenant, "idle"}, name)
      :ok = Admission.release(ref, name)

      for _ <- 1..4, do: {:ok, _} = Admission.try_acquire(:global, name)

      # 10 - 4 anonymous - 2 reserved
      assert length(hammer(name, "busy")) == 4
      assert length(hammer(name, "idle")) == 2
    end

    test "two tenants hammering above the cap each keep their floor and never pass the cap" do
      {_pid, name} = start_admission(pool_size: 12, reserved_headroom: 2)
      # both active before the contention starts
      for schema <- ["a", "b"] do
        {:ok, ref} = Admission.try_acquire({:tenant, schema}, name)
        :ok = Admission.release(ref, name)
      end

      parent = self()

      pids =
        for schema <- ["a", "b"], _ <- 1..20 do
          spawn_link(fn ->
            answer = Admission.try_acquire({:tenant, schema}, name)
            send(parent, {:answer, self(), schema, answer})
            Process.sleep(:infinity)
          end)
        end

      held =
        for pid <- pids do
          assert_receive {:answer, ^pid, schema, answer}, 1_000
          {schema, answer}
        end
        |> Enum.filter(&match?({_, {:ok, _}}, &1))
        |> Enum.frequencies_by(&elem(&1, 0))

      assert held["a"] >= 2
      assert held["b"] >= 2
      assert held["a"] + held["b"] == 10
      assert Admission.usage(name) == %{in_use: 10, cap: 10}

      Enum.each(pids, fn pid ->
        Process.unlink(pid)
        Process.exit(pid, :kill)
      end)
    end

    test "a quiet tenant arriving while one tenant holds the whole cap gets its floor as units free up" do
      {_pid, name} = start_admission(pool_size: 12, reserved_headroom: 2)

      [first, second, third | _] = hammer(name, "hog")
      assert {:error, :capacity} = Admission.try_acquire({:tenant, "quiet"}, name)

      :ok = Admission.release(first, name)
      # the freed unit is kept for the quiet tenant: the hog cannot take it back
      assert {:error, :capacity} = Admission.try_acquire({:tenant, "hog"}, name)
      assert {:ok, _} = Admission.try_acquire({:tenant, "quiet"}, name)

      :ok = Admission.release(second, name)
      assert {:error, :capacity} = Admission.try_acquire({:tenant, "hog"}, name)
      assert {:ok, _} = Admission.try_acquire({:tenant, "quiet"}, name)

      # the floor is reached: the next freed unit is anybody's again
      :ok = Admission.release(third, name)
      assert {:ok, _} = Admission.try_acquire({:tenant, "hog"}, name)
    end

    test "1000 random acquires and releases leak no unit and never go negative or past the cap" do
      {_pid, name} =
        start_admission(
          pool_size: 12,
          reserved_headroom: 2,
          max_in_flight_age_ms: 1,
          stale_sweep_interval_ms: 1
        )

      :rand.seed(:exsss, {3472, 1, 1})

      held =
        Enum.reduce(1..1000, [], fn step, held ->
          if held != [] and :rand.uniform(2) == 1 do
            {ref, rest} = List.pop_at(held, :rand.uniform(length(held)) - 1)
            :ok = Admission.release(ref, name)
            # a second release of the same ref changes nothing
            :ok = Admission.release(ref, name)
            check_counters!(name, step)
            rest
          else
            pool = Enum.random([:global, {:tenant, "a"}, {:tenant, "b"}, {:tenant, "c"}])
            answer = Admission.try_acquire(pool, name)

            # a purge in the middle of the run
            if rem(step, 97) == 0, do: :ok = Admission.forget_tenant("c", name)
            check_counters!(name, step)

            case answer do
              {:ok, ref} -> [ref | held]
              {:error, :capacity} -> held
            end
          end
        end)

      # let the stale sweep run over the held admissions: it logs, it releases nothing
      send(name, :sweep_stale)
      assert Admission.usage(name).in_use == length(held)

      Enum.each(held, &Admission.release(&1, name))

      state = :sys.get_state(name)
      assert state.global_in_use == 0
      assert state.refs == %{}
      assert Enum.all?(state.tenants, fn {_schema, entry} -> entry.in_use == 0 end)
    end
  end

  # An instance with floor 4 (cap 28 unless `pool_size` says otherwise) and `count`
  # tracked tenants that are active and hold nothing yet.
  defp start_active(count, opts \\ []) do
    {_pid, name} =
      start_admission(Keyword.merge([pool_size: 30, reserved_headroom: 2, tenant_floor: 4], opts))

    tenants = Enum.map(1..count, &"t#{&1}")

    for schema <- tenants do
      {:ok, ref} = Admission.try_acquire({:tenant, schema}, name)
      :ok = Admission.release(ref, name)
    end

    {name, tenants}
  end

  defp hammer(name, schema) do
    Stream.repeatedly(fn -> Admission.try_acquire({:tenant, schema}, name) end)
    |> Enum.take_while(&match?({:ok, _}, &1))
    |> Enum.map(fn {:ok, ref} -> ref end)
  end

  defp check_counters!(name, step) do
    state = :sys.get_state(name)
    assert state.global_in_use == map_size(state.refs), "step #{step}"
    assert state.global_in_use <= state.global_cap, "step #{step}"
    assert Enum.all?(state.tenants, fn {_, entry} -> entry.in_use >= 0 end), "step #{step}"
  end

  # T-3465 (problem report SR-7): QA runs a pool of 20 with a headroom of 2 (global
  # cap 18). With four companies tracked one company's share is max(div(18, 4), 1) = 4,
  # so a page that sends nine reads at once gets five of them refused.
  describe "T-3465: nine requests of one company at once on the QA settings" do
    # Nine callers, each holding its admission until told to stop, as nine requests
    # that are all still running would.
    defp nine_at_once(name, schema) do
      parent = self()

      callers =
        for _ <- 1..9 do
          spawn_link(fn ->
            send(parent, {:answer, self(), Admission.try_acquire({:tenant, schema}, name)})

            receive do
              :done -> :ok
            end
          end)
        end

      answers =
        for caller <- callers do
          assert_receive {:answer, ^caller, answer}
          answer
        end

      Enum.each(callers, &send(&1, :done))
      Enum.frequencies_by(answers, &elem(&1, 0))
    end

    test "four tracked tenants -> share 4: four are admitted, five are refused as capacity" do
      {_pid, name} = start_admission(pool_size: 20, reserved_headroom: 2)
      assert Admission.global_cap(name) == 18

      # three other companies, each tracked and holding nothing
      for other <- ["t2", "t3", "t4"] do
        {:ok, ref} = Admission.try_acquire({:tenant, other}, name)
        :ok = Admission.release(ref, name)
      end

      assert nine_at_once(name, "t1") == %{ok: 4, error: 5}
      # the refusals are the tenant's share, not the node: 14 global units are still free
      assert {:ok, _ref} = Admission.try_acquire(:global, name)
    end

    test "the same company tracked alone -> share 18: all nine are admitted" do
      {_pid, name} = start_admission(pool_size: 20, reserved_headroom: 2)

      assert nine_at_once(name, "t1") == %{ok: 9}
    end
  end

  # ISS-0421 §3a/§7: `global_cap/1` is a new read-only accessor added so
  # `Letflow.Scheduler.Poller`'s six Admission-gated sweeps can derive their
  # `Task.async_stream/3` `max_concurrency:` bound live, instead of a
  # hardcoded literal (`handoffs/WF03-ISS0421-20260904/step-04-reviewer.json`
  # FAILed the earlier draft precisely because a hardcoded `8` only happened
  # to equal `Admission.global_cap` at DEFAULT config). This describe block
  # proves the accessor genuinely reads LIVE per-instance state -- not a
  # hardcoded/cached default -- by starting an instance at a NON-default
  # `pool_size`/`reserved_headroom` pair (the same `pool_size: 3,
  # reserved_headroom: 2` config REQ-218's own poller tests already use) and
  # asserting the derived value, not the default-config value of 8.
  describe "ISS-0421: global_cap/1 reads this instance's own live global_cap, not a default" do
    test "pool_size: 3, reserved_headroom: 2 -> global_cap/1 returns 1, not the default-config 8" do
      {_pid, name} = start_admission(pool_size: 3, reserved_headroom: 2)

      assert Admission.global_cap(name) == 1
    end

    test "global_cap/1 tracks a pool_size override with no other code edit, mirroring try_acquire/2's own admitted count" do
      {_pid, name} = start_admission(pool_size: 12, reserved_headroom: 2)
      # cap == 10 -- a different non-default value from the test above,
      # proving the accessor is not merely returning a second hardcoded
      # constant that happens to match one particular config.
      assert Admission.global_cap(name) == 10

      # Cross-check against try_acquire/2's own independently-implemented
      # admission count, so this test does not merely duplicate the same
      # arithmetic the accessor itself performs -- it proves the accessor's
      # return value is the SAME number the real admission gate enforces.
      refs = for _ <- 1..10, do: Admission.try_acquire(:global, name) |> elem(1)
      assert length(refs) == 10
      assert {:error, :capacity} = Admission.try_acquire(:global, name)
    end

    test "global_cap/1 with no override still returns the documented default-config derivation (8)" do
      {_pid, name} = start_admission(pool_size: 10, reserved_headroom: 2)
      assert Admission.global_cap(name) == 8
    end
  end

  # AC6: Letflow.Admission is present in Letflow.Application's supervision
  # tree, with its moduledoc stating explicitly whether it has an ordering
  # dependency.
  describe "AC6: present in the live supervision tree, no ordering dependency documented" do
    test "Letflow.Admission is supervised as its own child of Letflow.Supervisor.Infrastructure" do
      # REQ-219 (design req219-supervision-layering.md §1.1) moved
      # Letflow.Admission, along with the rest of the original flat
      # 20-child list, one level down from Letflow.Supervisor's own direct
      # children into Letflow.Supervisor.Infrastructure.
      children = Supervisor.which_children(Letflow.Supervisor.Infrastructure)

      admission_child =
        Enum.find(children, fn
          {_id, _pid, _type, [Letflow.Admission]} -> true
          _ -> false
        end)

      assert {_id, pid, :worker, [Letflow.Admission]} = admission_child
      assert is_pid(pid)
      assert Process.alive?(pid)
    end

    test "the running instance is usable end-to-end (proves it started from real config)" do
      assert {:ok, ref} = Admission.try_acquire(:global)
      assert :ok = Admission.release(ref)
    end

    test "the moduledoc states an explicit ordering-dependency stance" do
      {:docs_v1, _anno, :elixir, _format, %{"en" => moduledoc}, _meta, _docs} =
        Code.fetch_docs(Letflow.Admission)

      assert moduledoc =~ "ordering dependency"
    end
  end

  # AC7 (mix test / mix compile --warnings-as-errors) is verified by running
  # the suite itself, not by an in-suite assertion -- see the ELIXIR-DEV
  # handoff for quoted command output.

  # ISS-0437: forget_tenant/2 evicts a deactivated tenant's entry so it stops
  # permanently diluting every remaining active tenant's fair-share cap. See
  # lib/letflow/design/iss0437-admission-tenant-eviction.md §6.
  describe "ISS-0437: forget_tenant/2 tenant eviction" do
    test "forget_tenant/2 drops the evicted tenant's reserved floor, un-gating another tenant (Test 1)" do
      {_pid, name} = start_admission(pool_size: 6, reserved_headroom: 2)
      # global_cap == 4. "b" is active and one below its floor of 2, so "a"
      # may hold 4 - 1 - 1 = 2 while one global unit stays free for "b".
      assert {:ok, _b_ref} = Admission.try_acquire({:tenant, "b"}, name)
      assert length(hammer(name, "a")) == 2
      assert Admission.usage(name).in_use == 3

      assert :ok = Admission.forget_tenant("b", name)
      assert Admission.counters(name).tracked_tenants == 1

      # only possible because the reservation went with the entry
      assert {:ok, _a_ref} = Admission.try_acquire({:tenant, "a"}, name)
    end

    test "eviction while a ref is still held does not crash release/2, and the tenant never reactivates (Test 2)" do
      {_pid, name} = start_admission(pool_size: 3, reserved_headroom: 2)
      # cap == 1

      {:ok, ref} = Admission.try_acquire({:tenant, "c"}, name)
      assert {:error, :capacity} = Admission.try_acquire(:global, name)

      assert :ok = Admission.forget_tenant("c", name)

      # release of a ref whose schema was forgotten (and never reactivated)
      # must not raise
      assert :ok = Admission.release(ref, name)

      # the global unit was still freed correctly, despite the tenant-side
      # map having no entry to update
      assert {:ok, _} = Admission.try_acquire(:global, name)
    end

    test "reactivation resumes tracking with zero additional code (Test 3)" do
      {_pid, name} = start_admission(pool_size: 12, reserved_headroom: 2)
      # cap == 10

      {:ok, _} = Admission.try_acquire({:tenant, "d"}, name)
      {:ok, _} = Admission.try_acquire({:tenant, "e"}, name)
      assert :ok = Admission.forget_tenant("d", name)

      # "d" is admitted exactly as a never-before-seen schema would be: a fresh
      # entry at 0. "e" holds 1 and has 1 reserved; the evicted epoch's unit is
      # still held globally, so "d" gets 10 - 2 - 1 = 7.
      assert length(hammer(name, "d")) == 7
      assert :sys.get_state(name).tenants["d"].in_use == 7
    end

    test "deactivate -> reactivate -> stale pre-eviction releases never corrupt the fresh entry's in_use (Test 4)" do
      {_pid, name} = start_admission(pool_size: 7, reserved_headroom: 2)
      # global_cap == 5

      ref1 = Admission.try_acquire({:tenant, "a"}, name) |> elem(1)
      ref2 = Admission.try_acquire({:tenant, "a"}, name) |> elem(1)

      assert :ok = Admission.forget_tenant("a", name)

      # a post-reactivation request starts a fresh epoch at in_use 0 -> 1
      assert {:ok, _ref3} = Admission.try_acquire({:tenant, "a"}, name)
      assert :sys.get_state(name).tenants["a"].in_use == 1

      # the two STALE refs of the discarded epoch free their global units and
      # nothing of the fresh entry
      assert :ok = Admission.release(ref1, name)
      assert :ok = Admission.release(ref2, name)

      assert :sys.get_state(name).tenants["a"].in_use == 1
      assert Admission.usage(name).in_use == 1
    end
  end

  describe "atomicity (AC3 mutation-testing target)" do
    test "a rejected {:tenant, _} acquisition mutates neither counter" do
      {_pid, name} = start_admission(pool_size: 5, reserved_headroom: 2)
      # cap == 3, exhaust globally first
      {:ok, _} = Admission.try_acquire(:global, name)
      {:ok, _} = Admission.try_acquire(:global, name)
      {:ok, _} = Admission.try_acquire(:global, name)

      state_before = :sys.get_state(name)
      assert {:error, :capacity} = Admission.try_acquire({:tenant, "x"}, name)
      state_after = :sys.get_state(name)

      assert state_after.global_in_use == state_before.global_in_use
      # the tenant entry is still created (lazy tracking happens regardless
      # of outcome), but its in_use must remain 0 -- not incremented on a
      # rejected attempt
      assert state_after.tenants["x"].in_use == 0
    end
  end

  describe "T-1613: usage/1" do
    test "reports in_use and cap, following acquire and release" do
      {_pid, name} = start_admission(pool_size: 5, reserved_headroom: 2)
      cap = Admission.global_cap(name)
      assert %{in_use: 0, cap: ^cap} = Admission.usage(name)
      {:ok, ref} = Admission.try_acquire(:global, name)
      assert %{in_use: 1, cap: ^cap} = Admission.usage(name)
      :ok = Admission.release(ref, name)
      assert %{in_use: 0, cap: ^cap} = Admission.usage(name)
    end
  end
end
