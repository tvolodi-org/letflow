defmodule Letflow.CiSelectTestsTest do
  @moduledoc """
  T-1297 (L-24): `scripts/ci_select_tests.py` decides, from the changed-file list, whether a run
  executes bounded related backend tests or the extended suite; `ci.yml` wires it in. These tests run
  the real script against this repository's tree and pin the workflow's contract (required check
  names, 8-shard matrix, full-run paths, markers).
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @root Path.expand("../..", __DIR__)
  @script "scripts/ci_select_tests.py"
  @ci_yml Path.join(@root, ".github/workflows/ci.yml")
  @leaf "lib/letflow/modules/locations/tree.ex"

  @inventory_tests ~w(
    test/letflow/routers/tenant_admin_routes_test.exs
    test/letflow/routers/platform_scope_routes_test.exs
    test/letflow/api/platform_scope_inventory_test.exs
    test/letflow/scope_enforcement_on_e2e_test.exs
    test/letflow/scope_enforcement_flip_authority_test.exs
  )

  for {rule, path} <- [
        {"router", "lib/letflow/routers/me.ex"},
        {"module router", "lib/letflow/modules/stock/router.ex"},
        {"root router", "lib/letflow/router.ex"},
        {"route table", "lib/letflow/api/route_scope.ex"},
        {"route fixture", "test/fixtures/route_scope/tenant_wide_default_routes/core.txt"},
        {"plug", "lib/letflow/plugs/api_pipeline.ex"},
        {"authorization", "lib/letflow/api/authorization.ex"},
        {"permission", "lib/letflow/api/permission_matrix.ex"},
        {"scope", "lib/letflow/scope_enforcement/on_gate.ex"},
        {"module policies", "lib/letflow/modules/stock/stock.ex"},
        {"deleted router", "lib/letflow/routers/removed_t2223.ex"}
      ] do
    @tag timeout: 30_000
    test "I1 #{rule}: inventory checks survive bounded admission" do
      {kv, plan} = select([unquote(path)])
      assert kv["mode"] == "selective"

      # The plan holds at most 160 optional files plus the reserved checks (T-2691: the
      # fixed pins and the whole-tree scans are reserved and are never deferred).
      assert length(plan) <= 160 + String.to_integer(kv["reserved_count"])

      for test <- @inventory_tests do
        assert Enum.any?(plan, &String.ends_with?(&1, " " <> test)),
               "#{unquote(path)}: missing #{test}"
      end
    end
  end

  for path <- [
        "lib/letflow/engine/join_counter.ex",
        "priv/modules/stock/pack.json",
        "priv/repo/migrations/deleted_t2223.exs",
        "config/runtime.exs",
        "scripts/ci_select_tests.py",
        "scripts/new_t2223.py",
        ".github/workflows/ci.yml",
        ".github/actions/new_t2223/action.yml",
        "deploy/new_t2223.conf",
        "rel/overlays/new_t2223.sh",
        "mix.exs"
      ] do
    @tag timeout: 30_000
    test "I2 flag scan input #{path}: AC24 is in the final plan" do
      {kv, plan} = select([unquote(path)])
      assert kv["mode"] == "selective"

      assert Enum.any?(
               plan,
               &String.ends_with?(&1, " test/letflow/scope_enforcement_flip_authority_test.exs")
             )
    end
  end

  test "I3: unrelated web changes do not reserve conditional inventories" do
    {_, plan} = select(["web/src/x.tsx"])

    for test <- @inventory_tests do
      refute Enum.any?(plan, &String.ends_with?(&1, " " <> test))
    end
  end

  @stock_print_tests [
    "test/letflow/modules/stock/form_z1_router_test.exs",
    "test/letflow/modules/stock/form_z2_router_test.exs",
    "test/letflow/modules/stock/form_z6_router_test.exs",
    "test/letflow/modules/stock/document_print_router_test.exs",
    "test/letflow/documents/form_print_company_template_test.exs"
  ]

  for path <- [
        "lib/letflow/modules/stock/router.ex",
        "lib/letflow/modules/stock/document_print_source.ex",
        "lib/letflow/modules/stock/form_act.ex",
        "lib/letflow/documents/form_print.ex",
        "priv/print_forms/stock_act_transfer.json"
      ] do
    test "I6 T-4858: #{path} reserves the stock print route tests" do
      {_, plan} = select([unquote(path)])

      for test <- @stock_print_tests do
        assert Enum.any?(plan, &String.ends_with?(&1, " " <> test)), "missing #{test}"
      end
    end
  end

  test "I6a T-4858: an unrelated web change reserves none of the stock print route tests" do
    {_, plan} = select(["web/src/x.tsx"])

    for test <- @stock_print_tests do
      refute Enum.any?(plan, &String.ends_with?(&1, " " <> test))
    end
  end

  test "I3a: repository data readers are mapped and required by selective plans" do
    code = """
    import importlib.util
    import types
    spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
    s = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(s)
    tests = [p for p in s.tracked('.') if p.startswith('test/') and p.endswith('_test.exs')]
    readers = s.impact_reader_map('.', tests)
    mapped = set().union(*readers.values()) if readers else set()
    candidates = s.impact_reader_candidates('.', tests)
    assert candidates <= mapped, 'unmapped repository readers: ' + repr(sorted(candidates - mapped))
    pack = s.impact_tests(['priv/modules/stock/pack.json'], '.', tests)
    assert 'test/letflow/modules/fresh_tenant_shipped_active_test.exs' in pack
    assert 'test/letflow/modules/stock/stock_approve_tasks_test.exs' in pack
    assert not s.impact_tests(['web/src/unrelated.tsx'], '.', tests)
    args = types.SimpleNamespace(root='.', shards=8, per_shard=4, target_ms=1, standard_max_tests=160)
    try:
        s.bounded_plan(pack, ['priv/modules/stock/pack.json'], {}, args, tests)
    except ValueError as error:
        assert 'impact tests not all run' in str(error), error
    else:
        raise AssertionError('over-cap impact tests must fail closed')
    print('impact map coverage and selection PASS (%d readers)' % len(candidates))
    """

    assert {out, 0} =
             System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)

    assert out =~ "impact map coverage and selection PASS"
  end

  test "I4: every audit-route and platform-scope sibling is reserved" do
    siblings =
      Path.wildcard(Path.join(@root, "test/**/*_test.exs"))
      |> Enum.filter(fn path ->
        text = File.read!(path)
        String.contains?(text, "audit_routes") or String.contains?(text, "platform-scope route")
      end)
      |> Enum.map(&Path.relative_to(&1, @root))

    {_, plan} = select(["lib/letflow/routers/me.ex"])

    for test <- siblings -- ["test/letflow/ci_select_tests_test.exs"] do
      assert Enum.any?(plan, &String.ends_with?(&1, " " <> test)), "missing sibling #{test}"
    end
  end

  test "I5: inventories precede overflow and fail closed if the budget cannot hold them" do
    code = """
    import importlib.util, types
    spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
    s = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(s)
    files = [p for p in s.tracked('.') if p.startswith('test/') and p.endswith('_test.exs')]
    changed = ['lib/letflow/routers/me.ex']
    args = types.SimpleNamespace(root='.', shards=8, per_shard=4, target_ms=120000, standard_max_tests=160)
    weights, _ = s.read_manifest('test/shard_manifest.txt')
    lines, _, deferred, reserved = s.bounded_plan(files, changed, weights, args, files)
    required = s.safety_tests(files) | s.inventory_tests(changed, files, '.')
    assert required <= {line.split()[1] for line in lines}
    assert required.isdisjoint(deferred)
    # T-2691: the plan holds at most 160 optional files plus the reserved checks.
    assert deferred and len(lines) <= 160 + len(required)
    totals = {}
    optional = {}
    for line in lines:
        part, test = line.split()
        weight = max(1000, weights.get(test) or 15000)
        totals[part] = totals.get(part, 0) + weight
        if test not in required:
            optional[part] = optional.get(part, 0) + weight
    # T-2691: the per-partition target budgets the optional candidates. A reserved check may
    # overrun its own partition's target (the whole-tree scans include files slower than the
    # target); the whole run's budget is the hard bound.
    assert max(optional.values(), default=0) <= args.target_ms
    reserved_weight = sum(max(1000, weights.get(t) or 15000) for t in required)
    assert reserved_weight <= args.shards * args.per_shard * args.target_ms
    args.target_ms = 1
    try:
        s.bounded_plan(files, changed, weights, args, files)
    except ValueError as error:
        assert 'mandatory global check does not fit' in str(error)
    else:
        raise AssertionError('required checks must never be silently deferred')
    print('inventory budget PASS')
    """

    assert {"inventory budget PASS\n", 0} =
             System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
  end

  test "B7: identity risk coverage includes the enforcement family of root-level tests" do
    code = """
    import importlib.util
    spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
    s = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(s)
    family = ['test/letflow/scope_enforcement_test.exs',
              'test/letflow/scope_enforcement_on_e2e_test.exs',
              'test/letflow/scope_enforcement_flip_authority_test.exs']
    unrelated = 'test/letflow/scope_node_paths_test.exs'
    selected = s.risk_tests(['lib/letflow/identity.ex'], family + [unrelated], '.')
    assert selected == set(family), selected
    print('enforcement family PASS')
    """

    assert {"enforcement family PASS\n", 0} =
             System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
  end

  @tag timeout: 300_000
  test "B1: standard fallback cases always produce a bounded plan" do
    for event <- ["pull_request", "merge_group", "push"],
        files <- [
          ["lib/letflow/modules/stock/stock.ex", "docs/roles.md"],
          ["config/config.exs"],
          ["lib/letflow/identity.ex"],
          ["priv/permission_matrix/core.golden"],
          for(i <- 1..45, do: "docs/note#{i}.md")
        ] do
      {kv, plan} = select(files, ["--event", event])
      assert kv["mode"] == "selective", "#{event} #{inspect(files)}: #{inspect(kv)}"
      assert plan != []

      # At most 160 optional files plus the reserved checks (T-2691).
      assert length(plan) <= 160 + String.to_integer(kv["reserved_count"])

      assert Enum.any?(
               plan,
               &String.ends_with?(&1, " test/letflow/api/permission_matrix_test.exs")
             )
    end
  end

  test "B5: stock and web changes retain fixed identity, global and security-probe pins" do
    for changed <- ["lib/letflow/modules/stock/stock.ex", "web/src/x.tsx"] do
      {_, plan} = select([changed])

      for test <- [
            "test/letflow/api/permission_matrix_test.exs",
            "test/letflow/identity/binding_writers_scan_test.exs",
            "test/letflow/identity/tenant_update_changeset_removed_test.exs",
            "test/letflow/security_probe/g01_matrix_shard_0_test.exs",
            "test/letflow/security_probe/g01_matrix_shard_1_test.exs",
            "test/letflow/security_probe/g01_matrix_shard_2_test.exs",
            "test/letflow/security_probe/g01_matrix_shard_3_test.exs",
            "test/letflow/security_probe/g01_route_role_matrix_test.exs",
            "test/letflow/security_probe/g02_writer_start_inventory_test.exs",
            "test/letflow/security_probe/g03_source_provenance_test.exs",
            "test/letflow/security_probe/g05_audit_writer_matrix_test.exs",
            "test/letflow/security_probe/g05_audit_row_schema_test.exs",
            "test/letflow/security_probe/g06_outbound_http_inventory_test.exs",
            "test/letflow/security_probe/g06_outbound_dispatch_probes_test.exs",
            "test/letflow/security_probe/g07_cursor_codec_probe_test.exs",
            "test/letflow/security_probe/g07_cursor_traversal_probe_test.exs",
            "test/letflow/security_probe/g08_uat_safety_equivalence_test.exs",
            "test/letflow/security_probe/g09_migration_impact_test.exs",
            "test/letflow/security_probe/g10_config_registry_test.exs",
            "test/letflow/security_probe/g13_malformed_input_matrix_test.exs",
            "test/letflow/security_probe/g13_route_no_5xx_test.exs",
            "test/letflow/security_probe/g11_route_inventory_probe_test.exs",
            "test/letflow/security_probe/g11_secret_scan_probe_test.exs",
            "test/letflow/security_probe/g04_canary_detector_test.exs",
            "test/letflow/security_probe/g04_http_surfaces_test.exs",
            "test/letflow/security_probe/g04_outbound_surfaces_test.exs",
            "test/letflow/security_probe/g04_dlq_surface_test.exs"
          ] do
        assert Enum.any?(plan, &String.ends_with?(&1, " " <> test)), "#{changed}: missing #{test}"
      end
    end

    backend =
      @ci_yml |> YamlElixir.read_from_file!() |> get_in(["jobs", "changes", "outputs", "backend"])

    assert backend == "true"
  end

  # G-09: a tenant-migration change shifts the manifest positions the tenant tests pin. The
  # manifest-position, table-oracle and replay cases are mandatory for it: they may not be
  # deferred to the nightly run.
  test "B5m: a migration change runs every manifest-position, table-oracle and replay test" do
    for changed <- [
          "priv/repo/migrations/20261121100001_allow_zero_count_set_legs.exs",
          "lib/letflow/tenant_provisioning.ex"
        ] do
      {kv, plan} = select([changed])
      assert kv["mode"] == "selective", "#{changed}: #{inspect(kv)}"

      listed =
        "test/fixtures/security_probes/g09_migration_impact_tests.txt"
        |> File.read!()
        |> String.split("\n")
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == "" or String.starts_with?(&1, "#")))

      assert listed != [], "the migration impact list is empty"

      for test <- listed do
        assert Enum.any?(plan, &String.ends_with?(&1, " " <> test)), "#{changed}: missing #{test}"
      end
    end
  end

  @tag :tmp_dir
  test "B6: a bounded green push cannot clear a red nightly", %{tmp_dir: dir} do
    step =
      @ci_yml
      |> YamlElixir.read_from_file!()
      |> get_in(["jobs", "full_run_marker", "steps"])
      |> Enum.find(&(&1["name"] == "Move the markers"))

    git = Path.join(dir, "git")

    File.write!(
      git,
      "#!/bin/sh\necho \"$*\" >> \"$GIT_CALLS\"\n[ \"$*\" != 'rev-parse HEAD' ] || echo head456\nexit 0\n"
    )

    File.chmod!(git, 0o755)
    calls = Path.join(dir, "calls.txt")

    for {event, frontend, clears?} <- [
          {"push", "success", false},
          {"schedule", "success", true},
          {"workflow_dispatch", "success", true},
          {"schedule", "failure", false}
        ] do
      File.write!(calls, "")

      {out, 0} =
        System.cmd("bash", ["-c", step["run"]],
          cd: @root,
          stderr_to_stdout: true,
          env: [
            {"PATH", dir <> ":" <> System.get_env("PATH")},
            {"GIT_CALLS", calls},
            {"RESULT", "success"},
            {"EVENT_NAME", event},
            {"FRONTEND_RESULT", frontend},
            {"MOBILE_RESULT", "success"},
            {"GITHUB_STEP_SUMMARY", Path.join(dir, "summary.md")}
          ]
        )

      assert String.contains?(File.read!(calls), "push origin :refs/tags/ci-main-red") == clears?,
             out
    end
  end

  defp select(files, extra \\ []) do
    plan = Path.join(System.tmp_dir!(), "sel_plan_#{System.unique_integer([:positive])}.txt")
    input = Enum.join(files, "\n") <> "\n"
    base = ["--event", "merge_group", "--plan-out", plan]

    {out, 0} =
      System.cmd(
        "bash",
        ["-c", "printf '%s' \"$IN\" | python3 -I #{@script} \"$@\"", "_" | base ++ extra],
        cd: @root,
        env: [{"IN", input}]
      )

    kv =
      out
      |> String.split("\n", trim: true)
      |> Map.new(fn l ->
        [k, v] = String.split(l, "=", parts: 2)
        {k, v}
      end)

    plan_lines =
      if File.exists?(plan), do: File.read!(plan) |> String.split("\n", trim: true), else: []

    File.rm(plan)
    {kv, plan_lines}
  end

  # The selector against the real tree, with the deferred list: a deferred whole-tree scan
  # is a scan that does not run until the nightly job.
  defp select_with_deferred(files, event \\ "merge_group") do
    plan = Path.join(System.tmp_dir!(), "sel_plan_#{System.unique_integer([:positive])}.txt")

    deferred =
      Path.join(System.tmp_dir!(), "sel_deferred_#{System.unique_integer([:positive])}.txt")

    input = Enum.join(files, "\n") <> "\n"

    {out, 0} =
      System.cmd(
        "bash",
        [
          "-c",
          "printf '%s' \"$IN\" | python3 -I #{@script} \"$@\"",
          "_",
          "--event",
          event,
          "--plan-out",
          plan,
          "--deferred-out",
          deferred
        ],
        cd: @root,
        env: [{"IN", input}]
      )

    kv =
      out
      |> String.split("\n", trim: true)
      |> Map.new(fn l ->
        [k, v] = String.split(l, "=", parts: 2)
        {k, v}
      end)

    plan_lines =
      if File.exists?(plan), do: File.read!(plan) |> String.split("\n", trim: true), else: []

    deferred_lines =
      if File.exists?(deferred),
        do: File.read!(deferred) |> String.split("\n", trim: true),
        else: []

    File.rm(plan)
    File.rm(deferred)
    {kv, plan_lines, deferred_lines}
  end

  # The whole-tree readers of the real tree, derived by the ORACLE of the class
  # (`test/fixtures/ci_select_tests/whole_tree_class.py`), NOT by the selector: the test
  # does not take the selector's word for the class it reserves.
  #
  # The oracle derives the class from the tree on its own: a test that reads a whole tree
  # of the backend source, directly (a glob over a backend-source root) or through a
  # helper module of lib/ that walks a tree (the scan of the role-scope-grants writers
  # calls `Scan.scan(["lib", "priv/modules"])`, so its wildcard lives in the called
  # scanner and not in the test source). A scan of a tree outside the backend source
  # (the handoff tree, the test tree) is not a member: a backend-source diff cannot
  # break its pin.
  @whole_tree_class_oracle "test/fixtures/ci_select_tests/whole_tree_class.py"

  defp whole_tree_readers do
    {out, 0} =
      System.cmd("python3", ["-I", "-B", @whole_tree_class_oracle, "."],
        cd: @root,
        stderr_to_stdout: true
      )

    out |> String.split("\n", trim: true)
  end

  # The test path of a plan line ("<partition> <path>").
  defp plan_path(line), do: line |> String.split(" ", parts: 2) |> List.last()

  test "S1: a leaf lib change selects its related tests and only some shards" do
    {kv, plan} = select([@leaf])
    assert kv["mode"] == "selective", inspect(kv)
    assert String.to_integer(kv["selected_count"]) in 1..600
    # reason contains "test files" in both normal and single-module formats
    assert kv["reason"] =~ "test files", inspect(kv)
    assert Enum.all?(plan, &Regex.match?(~r/^\d+ test\/.+_test\.exs$/, &1))
    assert length(plan) == String.to_integer(kv["selected_count"])
  end

  test "S2: a changed test file is always in the plan" do
    t = "test/letflow/ci_heavy_paths_test.exs"
    {kv, plan} = select([t])
    assert kv["mode"] == "selective"
    assert Enum.any?(plan, &String.ends_with?(&1, " " <> t))
  end

  @red_list_24_nov ~w(
    test/letflow/engine/swiftroute_escalation_timer_test.exs
    test/letflow/simulation/req206_swiftroute_test.exs
    test/letflow/engine/vortex_escalation_timer_test.exs
    test/letflow/engine/meridian_loan_escalation_timer_test.exs
    test/letflow/definitions/req462_shipped_required_outputs_adoption_test.exs
    test/letflow/engine/shipped_definition_variable_schemas_engine_test.exs
    test/letflow/engine/regulatory_review_timer_path_test.exs
    test/letflow/scripts/swiftroute_decision_forms_fixture_test.exs
    test/letflow/engine/req462_meridian_required_outputs_test.exs
    test/letflow/engine/req462_vortex_release_required_outputs_test.exs
    test/letflow/engine/req462_vortex_deviation_required_outputs_test.exs
    test/letflow/engine/req530_incident_required_outputs_test.exs
    test/letflow/definitions/entity_writes_activator_test.exs
    test/letflow/simulation/runner_template_and_outcomes_test.exs
    test/letflow/simulation/seed_idempotency_test.exs
    test/letflow/simulation/runner_test.exs
    test/letflow/engine/sub_process_service_task_after_test.exs
    test/letflow/engine_distinct_from_test.exs
  )

  describe "T-2737 activation and probe selection" do
    @describetag timeout: 60_000

    for path <- [
          "lib/letflow/outbound_destinations.ex",
          "lib/letflow/definitions.ex",
          "lib/letflow/definitions/semantic_validation.ex",
          "lib/letflow/routers/definitions.ex"
        ] do
      test "P1 #{path} selects the 18 modules of the 24 Nov red list" do
        {kv, plan} = select([unquote(path)])
        assert kv["mode"] == "selective"

        for test <- @red_list_24_nov do
          assert Enum.any?(plan, &String.ends_with?(&1, " " <> test)), "missing #{test}"
        end
      end
    end

    test "P2 the red list files exist and the fixture lists exactly them" do
      listed =
        Path.join(@root, "test/fixtures/ci_selection/activation_tests.txt")
        |> File.read!()
        |> String.split("\n", trim: true)
        |> Enum.reject(&String.starts_with?(&1, "#"))

      assert Enum.sort(listed) == Enum.sort(@red_list_24_nov)
      for f <- listed, do: assert(File.exists?(Path.join(@root, f)), f)
    end

    test "P3 every probe file of security_probe/ is selected for router, permission, guard and activation diffs" do
      probes =
        Path.wildcard(Path.join(@root, "test/letflow/security_probe/*_test.exs"))
        |> Enum.map(&Path.relative_to(&1, @root))

      for path <- [
            "lib/letflow/routers/me.ex",
            "lib/letflow/api/permission_matrix.ex",
            "lib/letflow/plugs/api_pipeline.ex",
            "lib/letflow/outbound_destinations.ex",
            "lib/letflow/definitions.ex"
          ] do
        {_kv, plan} = select([path])

        for probe <- probes do
          assert Enum.any?(plan, &String.ends_with?(&1, " " <> probe)),
                 "#{path}: missing #{probe}"
        end
      end
    end

    test "P4 an unrelated lib change does not pull the activation list" do
      {_kv, plan} = select([@leaf])

      refute Enum.any?(
               plan,
               &String.ends_with?(
                 &1,
                 " test/letflow/definitions/entity_writes_activator_test.exs"
               )
             )
    end
  end

  @tag timeout: 180_000
  test "S3: sensitive paths select bounded high-risk coverage" do
    for p <- [
          "priv/repo/migrations/20261101000000_x.exs",
          "config/test.exs",
          "mix.exs",
          "mix.lock",
          "test/support/tenant_fixture.ex",
          ".github/workflows/ci.yml",
          "scripts/ci_select_tests.py",
          "test/shard_manifest.txt",
          "lib/letflow/ledger/entry.ex"
        ] do
      {kv, _} = select([@leaf, p])
      assert kv["mode"] == "selective", "#{p}: #{inspect(kv)}"
      assert kv["reason"] != ""
    end
  end

  @tag timeout: 120_000
  test "S3b: module-write authorization and module installs select high-risk tests" do
    for p <- [
          "lib/letflow/modules/installs.ex",
          "lib/letflow/modules/tenant_module.ex",
          "lib/letflow/entities/handler_writes.ex",
          "lib/letflow/engine.ex",
          "lib/letflow/modules/install_context.ex",
          "lib/letflow/definitions/module_writes.ex",
          "lib/letflow/definitions/solution_pack_install.ex",
          "lib/letflow/entities/entity_port_impl.ex",
          "lib/letflow/routers/tenant_modules.ex"
        ] do
      {kv, _} = select([p])
      assert kv["mode"] == "selective", "#{p}: #{inspect(kv)}"
    end
  end

  @tag timeout: 120_000
  test "S3d: role and permission seeding selects bounded coverage" do
    for p <- [
          "priv/permission_matrix/core.golden",
          "test/support/tenant_fixture.ex",
          "lib/letflow/identity.ex",
          "lib/letflow/identity/role_registry.ex",
          "lib/letflow/identity/role_backfill.ex",
          "lib/letflow/identity_migration.ex"
        ] do
      {kv, _} = select([p])
      assert kv["mode"] == "selective", "#{p}: #{inspect(kv)}"
    end
  end

  # T-2137: lib/letflow/modules/<m>/stock.ex and exam.ex define role_grants but are module-scoped;
  # after T-2136 they use single-module selective mode (global pins cover permission matrix).
  test "S3e: a module-scoped role_grants file uses single-module mode, not full (T-2137)" do
    for p <- [
          "lib/letflow/modules/stock/stock.ex",
          "lib/letflow/modules/exam/exam.ex"
        ] do
      {kv, _} = select([p])
      assert kv["mode"] == "selective", "#{p}: #{inspect(kv)}"
      assert kv["reason"] =~ "single module", "#{p}: #{inspect(kv)}"
    end
  end

  test "S3c: an engine change also selects the record-trigger and engine tests (T-1403)" do
    {kv, plan} = select(["lib/letflow/engine/join_counter.ex"])

    assert kv["mode"] == "selective", inspect(kv)
    assert Enum.any?(plan, &String.contains?(&1, "test/letflow/record_triggers/"))
    assert Enum.any?(plan, &String.contains?(&1, "test/letflow/engine/"))
  end

  test "S4: more than 40 changed files select bounded coverage" do
    files = for i <- 1..41, do: "docs/note#{i}.md"
    {kv, _} = select(files)
    assert kv["mode"] == "selective"
    assert kv["reason"] =~ "41 changed files"
  end

  test "S5: only nightly and manual run can run the full suite" do
    {kv, plan} = select([@leaf], ["--kill-switch", "off"])
    assert kv["mode"] == "selective"
    assert kv["reason"] =~ "kill switch"
    assert plan != []

    for ev <- ["schedule", "workflow_dispatch"] do
      {kv, _} = select([@leaf], ["--event", ev])
      assert kv["mode"] == "full", ev
    end

    assert {%{"mode" => "selective"}, [_ | _]} = select([])
  end

  test "S7: red-main fix and missing timing manifest stay bounded" do
    {kv, _} = select([@leaf], ["--force-full", "main red, fix group"])

    assert kv["mode"] == "selective"
    assert kv["reason"] =~ "main red, fix group (bounded repair)"

    {kv, _} = select([@leaf], ["--manifest", "test/does_not_exist.txt"])
    assert kv["mode"] == "selective"
    assert kv["reason"] =~ "unreadable"
  end

  test "S8: a deleted lib file uses the bounded safety set" do
    {kv, _} = select(["lib/letflow/no_such_file_t1297.ex"])
    assert kv["mode"] == "selective"
    assert kv["reason"] =~ "removed or renamed"
  end

  test "B2: partition budgets defer overflow in priority order" do
    code = """
    import importlib.util, json, types
    spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
    s = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(s)
    files = ['test/letflow/example/case%d_test.exs' % i for i in range(200)]
    args = types.SimpleNamespace(root='.', shards=2, per_shard=4, target_ms=10000, standard_max_tests=160)
    weights = dict.fromkeys(files, 3000)
    lines, skip, deferred, reserved = s.bounded_plan(files, [files[-1]], weights, args, files)
    chosen = [line.split()[1] for line in lines]
    totals = {}
    for line in lines:
        part, test = line.split()
        totals[part] = totals.get(part, 0) + weights[test]
    assert files[-1] in chosen, 'changed test has first priority'
    assert max(totals.values()) <= args.target_ms
    assert set(chosen).isdisjoint(deferred)
    assert set(chosen) | set(deferred) == set(files)
    assert len(chosen) == 24 and len(deferred) == 176
    print('bounded priority and overflow PASS')
    """

    assert {"bounded priority and overflow PASS\n", 0} =
             System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
  end

  @tag :tmp_dir
  test "B3: nightly summary names missed failures and handles missing evidence", %{tmp_dir: dir} do
    logs = Path.join(dir, "letflow_test_parallel.fixture")
    File.mkdir_p!(logs)
    plan = Path.join(dir, "standard.txt")
    File.write!(plan, "1 test/letflow/known_test.exs\n")

    File.write!(Path.join(logs, "partition-1.log"), """
      1) test missed branch (Letflow.MissedTest)
         test/letflow/missed_test.exs:12
         Assertion failed
      2) test already covered (Letflow.KnownTest)
         test/letflow/known_test.exs:9
    """)

    {out, 0} =
      System.cmd(
        "python3",
        [
          "-I",
          @script,
          "--nightly-log-dir",
          dir,
          "--standard-plan",
          plan,
          "--commit-range",
          "base123..head456"
        ],
        cd: @root
      )

    assert out =~ "selector miss count: 1"
    assert out =~ "Compared commit range: `base123..head456`"
    assert out =~ "selector miss: `test/letflow/missed_test.exs` — test missed branch"
    refute out =~ "selector miss: `test/letflow/known_test.exs`"

    {out, 0} =
      System.cmd("python3", ["-I", @script, "--nightly-log-dir", dir], cd: @root)

    assert out =~ "Selector coverage unavailable"
    refute out =~ "selector miss count: 0"
  end

  @tag :tmp_dir
  test "B4: the workflow fails closed on selector failure or an unbounded response", %{
    tmp_dir: dir
  } do
    step =
      @ci_yml
      |> YamlElixir.read_from_file!()
      |> get_in(["jobs", "changes", "steps"])
      |> Enum.find(&(&1["id"] == "select"))

    File.mkdir_p!(Path.join(dir, "scripts"))

    for script <- ["ci_kill_switch.sh", "ci_emit_outputs.sh"] do
      File.cp!(Path.join([@root, "scripts", script]), Path.join([dir, "scripts", script]))
    end

    for body <- [
          "raise SystemExit(1)",
          "print('mode=full\\nreason=unsafe fallback\\nskip_shards=')",
          "print('mode=broken\\nreason=malformed\\nskip_shards=')",
          "print('mode=selective\\nreason=missing plan\\nskip_shards=')"
        ] do
      File.write!(Path.join([dir, "scripts", "ci_select_tests.py"]), body)
      output = Path.join(dir, "outputs.txt")
      File.write!(output, "")

      {out, status} =
        System.cmd("bash", ["-c", step["run"]],
          cd: dir,
          stderr_to_stdout: true,
          env: [
            {"EVENT_NAME", "push"},
            {"RUNNER_TEMP", dir},
            {"GITHUB_OUTPUT", output},
            {"GITHUB_STEP_SUMMARY", Path.join(dir, "summary.md")},
            {"PUSH_BEFORE", String.duplicate("0", 40)},
            {"PUSH_AFTER", "unavailable"},
            {"KILL", ""},
            {"PROBE", "false"},
            {"FORCE_FULL", "bounded repair test"}
          ]
        )

      assert status == 1, out
      assert out =~ "refusing to run without a bounded plan"
      refute File.read!(output) =~ "mode=full"
    end
  end

  test "S9: plan partitions are contiguous from 1 and idle shards are the tail" do
    {kv, plan} = select([@leaf])

    parts =
      plan
      |> Enum.map(&(&1 |> String.split(" ") |> hd() |> String.to_integer()))
      |> Enum.uniq()
      |> Enum.sort()

    assert parts == Enum.to_list(1..length(parts))
    active = ceil(length(parts) / 4)
    expected = if active >= 8, do: "", else: Enum.join((active + 1)..8, " ")
    assert kv["skip_shards"] == expected
  end

  test "S10: web-only change runs the fixed safety set" do
    {kv, plan} = select(["web/src/x.tsx"])
    assert kv["mode"] == "selective"
    assert String.to_integer(kv["selected_count"]) >= 9
    assert plan != []
    refute kv["skip_shards"] == "1 2 3 4 5 6 7 8"
  end

  # T-2606 (G18): the UAT runner tooling has no mix test of its own; the test that runs its stdlib suite
  # is a mandatory check for a change of that tooling, so it may not be deferred to the nightly run.
  describe "UAT runner tooling (T-2606)" do
    @tag timeout: 30_000
    test "a change of the UAT runner runs the test of that tooling" do
      {kv, plan} = select(["scripts/uat/runner.py"])
      assert kv["mode"] == "selective"
      assert Enum.any?(plan, &String.ends_with?(&1, " test/scripts/uat_tooling_test.exs"))
    end

    @tag timeout: 30_000
    test "a change of a test of the UAT tooling runs the test of that tooling" do
      {_, plan} = select(["scripts/uat/tests/test_platform_residue.py"])
      assert Enum.any?(plan, &String.ends_with?(&1, " test/scripts/uat_tooling_test.exs"))
    end
  end

  describe "pull-request diff range (T-1303)" do
    @tag :tmp_dir
    test "three dots list only the PR's files when the base branch moved", %{tmp_dir: dir} do
      git = fn args ->
        {out, 0} =
          System.cmd("git", ["-c", "user.name=t", "-c", "user.email=t@example.com" | args],
            cd: dir,
            stderr_to_stdout: true
          )

        String.trim(out)
      end

      git.(["init", "-q", "-b", "main"])
      File.write!(Path.join(dir, "a.txt"), "a")
      git.(["add", "."])
      git.(["commit", "-qm", "root"])
      git.(["checkout", "-qb", "pr"])
      File.write!(Path.join(dir, "pr_only.txt"), "p")
      git.(["add", "."])
      git.(["commit", "-qm", "pr"])
      pr_head = git.(["rev-parse", "HEAD"])
      git.(["checkout", "-q", "main"])
      File.write!(Path.join(dir, "main_moved.txt"), "m")
      git.(["add", "."])
      git.(["commit", "-qm", "main moved"])
      base_tip = git.(["rev-parse", "HEAD"])

      two = git.(["diff", "--name-only", base_tip, pr_head]) |> String.split("\n", trim: true)

      three =
        git.(["diff", "--name-only", base_tip <> "..." <> pr_head])
        |> String.split("\n", trim: true)

      assert Enum.sort(two) == ["main_moved.txt", "pr_only.txt"]
      assert three == ["pr_only.txt"]

      # the script, fed the three-dot list, counts the PR's own files only
      {kv, _} =
        select(["lib/letflow/modules/locations/tree.ex" | three], ["--event", "pull_request"])

      assert kv["reason"] =~ "2 changed" or kv["mode"] == "selective"
    end

    test "every pull_request diff in ci.yml is a merge-base diff" do
      yml = File.read!(@ci_yml)
      assert yml =~ ~s(DOTS="...")
      assert yml =~ ~s(git diff --name-only "${BASE_SHA}${DOTS}${HEAD_SHA}")
      assert yml =~ ~s(git diff --name-only --no-renames "${BASE}${DOTS}${HEAD}")
      refute yml =~ ~s(git diff --name-only "$BASE_SHA" "$HEAD_SHA")
      assert yml =~ "Changed files: ${nfiles:-unknown}"
    end
  end

  describe "ci.yml contract (criterion 4)" do
    setup do
      {:ok, yml: File.read!(@ci_yml)}
    end

    test "required check names and the 8-shard matrix are unchanged", %{yml: yml} do
      assert yml =~ "name: Backend gate (mix letflow.check)"
      assert yml =~ "name: Frontend gate (npm run check)"
      assert yml =~ "shard: [1, 2, 3, 4, 5, 6, 7, 8]"
      assert yml =~ ~s(cron: "17 1 * * *")
      assert yml =~ "ci_docs_only.sh"
    end

    test "selection step, kill switch, counter tag, red marker and mode summary are wired", %{
      yml: yml
    } do
      assert yml =~ "scripts/ci_select_tests.py"
      assert yml =~ "vars.CI_SELECTIVE"
      assert yml =~ "ci-main-red"
      assert yml =~ "main full CI red"
      assert yml =~ "TEST_PARALLEL_PLAN"
      assert yml =~ ~s(Backend tests: ${MODE:-unknown})
      assert yml =~ "contents: write"
    end

    test "docs describe the scheme" do
      doc = File.read!(Path.join([@root, "docs", "merge" <> "-queue.md"]))
      assert doc =~ "ci-main-red"
      assert doc =~ "CI_SELECTIVE"
    end
  end

  describe "unit tier on a pull request (T-5420)" do
    @unit_tag ~r/^\s*@(?:module|describe)?tag :unit\b/m

    test "every no-database test file is planned exactly once, and nothing selected is dropped" do
      {tracked, 0} = System.cmd("git", ["ls-files", "test"], cd: @root)

      unit =
        for path <- String.split(tracked, "\n", trim: true),
            String.ends_with?(path, "_test.exs"),
            File.read!(Path.join(@root, path)) =~ @unit_tag,
            do: path

      {_, without} = select([@leaf], ["--event", "pull_request"])
      {kv, plan} = select([@leaf], ["--event", "pull_request", "--unit-tier"])

      files = Enum.map(plan, &plan_path/1)
      assert files == Enum.uniq(files)
      assert unit -- files == []
      assert Enum.sort(files) == Enum.sort(Enum.uniq(unit ++ Enum.map(without, &plan_path/1)))

      parts = plan |> Enum.map(&(&1 |> String.split(" ") |> hd() |> String.to_integer()))
      assert parts |> Enum.uniq() |> Enum.sort() == Enum.to_list(1..32)
      assert kv["skip_shards"] == ""

      assert kv["unit_tier_count"] == Integer.to_string(length(unit))
      per_shard = kv["unit_tier_per_shard"] |> String.split() |> Enum.map(&String.to_integer/1)
      assert length(per_shard) == 8
      assert Enum.sum(per_shard) == length(unit)
      assert Enum.min(per_shard) > 0
    end

    test "ci.yml asks for it on a pull request only, and adds no job" do
      yml = File.read!(@ci_yml)
      assert yml =~ ~s{[ "$EVENT_NAME" = pull_request ] && args+=(--unit-tier)}
      assert yml =~ "unit tier: shard ${{ matrix.shard }}/${{ strategy.job-total }} runs"
      assert length(Regex.scan(~r/--unit-tier/, yml)) == 1
    end

    test "a nested test_parallel.sh run does not inherit the plan of the shard" do
      script = File.read!(Path.join(@root, "scripts/test_parallel.sh"))
      assert script =~ ~s(plan_path="${TEST_PARALLEL_PLAN:-}"\n)
      assert script =~ ~r/^unset TEST_PARALLEL_PLAN$/m
    end
  end

  describe "the exact set of money, ledger, access and tenant tests (T-5423)" do
    @exact_set "test/exact_set.txt"

    defp listed(file) do
      for line <- String.split(File.read!(Path.join(@root, file)), "\n", trim: true),
          name = line |> String.split("#") |> hd() |> String.trim(),
          name != "",
          do: name
    end

    test "every test of these kinds is in the set or left out with a reason" do
      code = """
      import subprocess, sys
      sys.path.insert(0, 'scripts')
      import ci_select_tests as s
      tests = [p for p in s.tracked('.') if p.startswith('test/') and p.endswith('_test.exs')]
      print('\\n'.join(s.exact_set_problems(tests, '.')), end='')
      """

      assert {"", 0} =
               System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
    end

    test "a pull request and a merge group run every listed file, whatever the selection says" do
      exact = listed(@exact_set)
      assert "test/letflow/ledger/post_balance_test.exs" in exact
      assert "test/letflow/plugs/auth_pipeline_test.exs" in exact
      assert "test/letflow/api/platform_escalation_guard_test.exs" in exact
      assert "test/letflow/routers/tenant_scope_enforcement_on_test.exs" in exact

      for event <- ["pull_request", "merge_group"] do
        {kv, plan} = select([@leaf], ["--event", event, "--exact-set"])
        files = Enum.map(plan, &plan_path/1)

        assert exact -- files == []
        assert files == Enum.uniq(files)
        assert kv["exact_set_file"] == @exact_set
        assert kv["exact_set_count"] == Integer.to_string(length(exact))
        assert kv["reason"] =~ "exact set #{@exact_set}: #{length(exact)} files"
      end
    end

    test "a web-only or docs-only change does not run it" do
      for path <- ["web/src/a.ts", "docs/requirements.yaml"] do
        {kv, _} = select([path], ["--event", "pull_request", "--exact-set"])
        assert kv["exact_set_count"] == "0"
      end
    end

    @tag :tmp_dir
    test "the check names a new test that is not listed, and a bad line", %{tmp_dir: dir} do
      seed =
        seed_tree(dir, "exact", [
          {"test/letflow/ledger/new_test.exs", ""},
          {"test/letflow/a_permission_test.exs", ""},
          {"test/letflow/api/x_tenant_guard_test.exs", ""},
          {"test/letflow/api/platform_x_guard_test.exs", ""},
          {"test/letflow/api_token_auth_x_test.exs", ""},
          {"test/letflow/x_secrets_test.exs", ""},
          {"test/letflow/api/scope/x_test.exs", ""},
          {"test/letflow/tenant_provisioner/x_test.exs", ""},
          {"test/letflow/routers/x_redaction_test.exs", ""},
          {"test/letflow/routers/x_participation_test.exs", ""},
          {"test/letflow/routers/x_restricted_test.exs", ""},
          {"test/letflow/scripts/sod_test.exs", ""},
          {"test/letflow/routers/x_visibility_test.exs", ""},
          {"test/letflow/engine/separation_of_duties_test.exs", ""},
          {"test/letflow/routers/x_distinct_from_test.exs", ""},
          {"test/letflow/routers/x_self_add_test.exs", ""},
          {"test/letflow/routers/identity_x_test.exs", ""},
          {"test/letflow/login_directory/x_test.exs", ""},
          {"test/letflow/x_cross_tenant_test.exs", ""},
          {"test/letflow/x_approval_test.exs", ""},
          {"test/letflow/approval/x_test.exs", ""},
          {"test/letflow/x_outbound_test.exs", ""},
          {@exact_set, "test/letflow/a_permission_test.exs\ntest/letflow/gone_test.exs  # x\n"}
        ])

      code = """
      import sys
      sys.path.insert(0, 'scripts')
      import ci_select_tests as s
      tests = [p for p in s.tracked('.') if p.endswith('_test.exs')]
      print('\\n'.join(s.exact_set_problems(tests, '.')))
      """

      {out, 0} = System.cmd("python3", ["-I", "-B", "-c", code], cd: seed)
      assert out =~ "add it to #{@exact_set}"
      assert out =~ "test/letflow/ledger/new_test.exs protects"

      for name <-
            ~w(api/x_tenant_guard api/platform_x_guard api_token_auth_x x_secrets api/scope/x
                     tenant_provisioner/x routers/x_redaction routers/x_participation
                     routers/x_restricted scripts/sod routers/x_visibility
                     engine/separation_of_duties routers/x_distinct_from routers/x_self_add
                     routers/identity_x login_directory/x x_cross_tenant x_approval approval/x
                     x_outbound) do
        assert out =~ "test/letflow/#{name}_test.exs protects"
      end

      assert out =~ "does not exist: test/letflow/gone_test.exs"
      assert out =~ "gives no # reason for test/letflow/a_permission_test.exs"
    end

    @tag :tmp_dir
    test "the cut-off is refused for a left-out file that needs no database", %{tmp_dir: dir} do
      pure = "test/letflow/identity/pure_test.exs"
      db = "test/letflow/identity/db_test.exs"

      seed =
        seed_tree(dir, "cut_off", [
          {pure, "defmodule PureTest do\n  use ExUnit.Case\nend\n"},
          {db, "defmodule DbTest do\n  use Letflow.DataCase\nend\n"},
          {@exact_set, ""},
          {"test/exact_set_left_out.txt",
           "#{pure}  # over the 3 s cut-off\n#{db}  # over the 3 s cut-off\n"}
        ])

      code = """
      import sys
      sys.path.insert(0, 'scripts')
      import ci_select_tests as s
      tests = [p for p in s.tracked('.') if p.endswith('_test.exs')]
      print('\\n'.join(s.exact_set_problems(tests, '.')))
      """

      {out, 0} = System.cmd("python3", ["-I", "-B", "-c", code], cd: seed)
      assert out =~ "#{pure} needs no database"
      refute out =~ "#{db} needs no database"
    end

    @tag :tmp_dir
    test "a missing list fails the selection", %{tmp_dir: dir} do
      seed = seed_tree(dir, "no_list", [{"test/letflow/ledger/new_test.exs", ""}])

      {out, code} =
        System.cmd(
          "bash",
          [
            "-c",
            "echo lib/letflow/x.ex | python3 -I -B scripts/ci_select_tests.py " <>
              "--event pull_request --exact-set"
          ],
          cd: seed
        )

      assert code == 1
      assert out =~ "mode=error"
      assert out =~ "exact set #{@exact_set} is missing or empty"
    end

    @tag timeout: 30_000
    test "a plan with the set is placed by the measured times, so the slow files do not pile up" do
      code = """
      import collections, sys, types
      sys.path.insert(0, 'scripts')
      import ci_select_tests as s
      tests = [p for p in s.tracked('.') if p.startswith('test/') and p.endswith('_test.exs')]
      exact = s.exact_set_tests(tests, '.')
      weights, _ = s.read_manifest('test/shard_manifest.txt')
      measured = {}
      for line in s.read(s.PLAN_WEIGHTS_FILE).splitlines():
          if line and not line.startswith('#'):
              measured[line.split()[0]] = float(line.split()[1])
      def cost(t):
          return measured[t] if t in measured else weights.get(t) or s.UNMEASURED_MS
      args = types.SimpleNamespace(shards=8, per_shard=4)
      plan, _ = s.add_whole_files([], exact, weights, args, 15000.0)
      placed = s.rebalance(plan, weights, '.', args)
      assert sorted(l.split()[1] for l in placed) == sorted(exact)
      load = collections.defaultdict(float)
      for line in placed:
          part, test = line.split()
          load[part] += cost(test)
      biggest = max(cost(t) for t in exact)
      mean = sum(load.values()) / 32
      assert max(load.values()) <= max(biggest, mean * 1.1), (max(load.values()), biggest, mean)
      print('OK', end='')
      """

      assert {"OK", 0} =
               System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
    end

    # Four files on two partitions. Without the placement by measured times they alternate by
    # name; with 0 ms read as "unmeasured" the last one joins the slow file.
    @tag :tmp_dir
    test "the script places its plan file by the measured times; 0 ms is a time",
         %{tmp_dir: dir} do
      [slow | zeros] = names = for n <- 1..4, do: "test/letflow/ledger/f#{n}_test.exs"
      weights = "#{slow} 6000\n" <> Enum.map_join(zeros, &"#{&1} 0\n")

      seed =
        seed_tree(
          dir,
          "placed",
          Enum.map(names, &{&1, ""}) ++
            [
              {@exact_set, Enum.map_join(names, &"#{&1}  # a\n")},
              {"test/plan_weights.txt", weights}
            ]
        )

      {out, 0} =
        System.cmd(
          "bash",
          [
            "-c",
            "echo lib/letflow/x.ex | python3 -I -B scripts/ci_select_tests.py " <>
              "--event pull_request --exact-set --shards 1 --per-shard 2 --plan-out plan.txt"
          ],
          cd: seed
        )

      assert out =~ "mode=selective"

      lines = String.split(File.read!(Path.join(seed, "plan.txt")), "\n", trim: true)

      plan =
        Map.new(lines, fn line ->
          line |> String.split(" ") |> Enum.reverse() |> List.to_tuple()
        end)

      assert Enum.sort(Map.keys(plan)) == names
      assert [other] = zeros |> Enum.map(&plan[&1]) |> Enum.uniq()
      assert other != plan[slow]
    end

    @tag :tmp_dir
    test "a listed file that does not exist fails the selection", %{tmp_dir: dir} do
      seed =
        seed_tree(dir, "gone_listed", [
          {"test/letflow/ledger/new_test.exs", ""},
          {@exact_set, "test/letflow/ledger/new_test.exs  # a\ntest/letflow/gone_test.exs  # b\n"}
        ])

      {out, code} =
        System.cmd(
          "bash",
          [
            "-c",
            "echo lib/letflow/x.ex | python3 -I -B scripts/ci_select_tests.py " <>
              "--event pull_request --exact-set"
          ],
          cd: seed
        )

      assert code == 1
      assert out =~ "mode=error"
      assert out =~ "do not exist (edit the list): test/letflow/gone_test.exs"
    end

    test "ci.yml passes it on every bounded run and prints the file" do
      yml = File.read!(@ci_yml)
      assert yml =~ ~r/^\s+args\+=\(--exact-set\)$/m
      assert yml =~ "grep -E '^unit_tier_|^exact_set_'"
    end
  end

  test "test_parallel.sh knows the plan hook and parses" do
    path = Path.join(@root, "scripts/test_parallel.sh")
    assert {_, 0} = System.cmd("bash", ["-n", path], env: Letflow.Test.TestParallelEnv.cmd_env())
    assert File.read!(path) =~ "TEST_PARALLEL_PLAN"
  end

  test "selective plan expects reports only from the partitions it launches (T-1318)" do
    src = File.read!(Path.join(@root, "scripts/test_parallel.sh"))
    # the plan lowers LAST; the expected report count follows it, full mode keeps N
    assert src =~ ~s(expected_reports="$N")
    assert src =~ "expected_reports=$((LAST - FIRST + 1))"
    assert src =~ ~s(if [ "$reporting_count" -ne "$expected_reports" ])
    refute src =~ ~s(if [ "$reporting_count" -ne "$N" ])
    # the expected-count line sits after the plan lowers LAST
    {plan_at, _} = :binary.match(src, "expected_reports=$((LAST - FIRST + 1))")
    {check_at, _} = :binary.match(src, ~s(-ne "$expected_reports"))
    assert plan_at < check_at
  end

  test "the plan output ends with a newline before its delimiter (GH Actions output)" do
    yml = File.read!(@ci_yml)
    script = File.read!(Path.join(@root, "scripts/ci_emit_outputs.sh"))
    # `printf '%s'` without a newline glues PLAN_EOF to the last plan line and the step fails
    # with "Matching delimiter not found 'PLAN_EOF'". ci.yml delegates to the script (tested
    # in ci_emit_outputs_test.exs), which prints the plan with a trailing newline.
    assert yml =~ "bash scripts/ci_emit_outputs.sh"
    refute yml =~ ~S|printf '%s'; echo "PLAN_EOF"|
    assert script =~ ~S|printf '%s\n'|
  end

  describe "single-module selective mode (T-2137)" do
    @stock_lib "lib/letflow/modules/stock/count_posting.ex"
    @stock_priv "priv/modules/stock/pack.json"
    @exam_lib "lib/letflow/modules/exam/authoring.ex"

    test "M1: a stock-only lib diff selects no exam test" do
      {kv, plan} = select([@stock_lib])
      assert kv["mode"] == "selective", inspect(kv)
      assert kv["reason"] =~ "single module stock", inspect(kv)

      # No exam FEATURE test is planned for a stock-only diff. The exam whole-tree scan
      # (it pins that only the SMTP transport touches the mail libraries) is a member of
      # the reserved class of T-2691 and is planned for every backend diff, because a
      # change anywhere in `lib/` can break its pin.
      readers = whole_tree_readers()

      for line <- plan, String.contains?(line, "test/letflow/modules/exam/") do
        test = plan_path(line)
        assert test in readers, "exam test appeared in plan for stock-only diff: #{test}"
      end
    end

    test "M2: a stock-only diff selects the global pin tests (permission matrix, ledger reg, engine floor)" do
      {kv, plan} = select([@stock_lib])
      assert kv["mode"] == "selective"

      assert Enum.any?(
               plan,
               &String.ends_with?(&1, " test/letflow/api/permission_matrix_test.exs")
             ),
             "permission_matrix_test not in plan"

      assert Enum.any?(
               plan,
               &String.ends_with?(&1, " test/letflow/modules/ledger_registration_test.exs")
             ),
             "ledger_registration_test not in plan"

      assert Enum.any?(plan, &String.contains?(&1, "test/letflow/engine/")),
             "engine floor tests not in plan"
    end

    test "M3: a priv/modules/stock change is single-module selective and selects stock tests" do
      {kv, plan} = select([@stock_priv])
      assert kv["mode"] == "selective", inspect(kv)
      assert kv["reason"] =~ "single module stock", inspect(kv)

      assert Enum.any?(plan, &String.contains?(&1, "test/letflow/modules/stock/")),
             "stock tests not in plan for priv/modules/stock change"

      assert Enum.any?(
               plan,
               &String.ends_with?(&1, " test/letflow/api/permission_matrix_test.exs")
             ),
             "permission_matrix_test not in plan"
    end

    test "M4: a priv/modules change spanning two modules stays bounded" do
      {kv, _} = select([@stock_priv, "priv/modules/exam/pack.json"])
      assert kv["mode"] == "selective", inspect(kv)
      assert kv["reason"] =~ "multiple modules", inspect(kv)
    end

    test "M5: a lib change touching two modules falls back to normal closure (not single-module)" do
      {kv, _} = select([@stock_lib, @exam_lib])

      # Two-module diff: not single-module mode; normal closure applies (still selective for small diffs).
      refute kv["reason"] =~ "single module", inspect(kv)
    end
  end

  # T-3287 (D-217): the hard accepted_manifest_hashes check of a stock pack bump is a reserved
  # check: a bump may not merge with it deferred to the nightly run.
  describe "stock pack bump upgrade proof (T-3287)" do
    @bump_test "test/letflow/modules/stock/pack_bump_upgrade_test.exs"

    for {rule, paths} <- [
          {"module version and pack",
           ["lib/letflow/modules/stock/stock.ex", "priv/modules/stock/pack.json"]},
          {"module entry file", ["lib/letflow/modules/stock/stock.ex"]},
          {"pack file", ["priv/modules/stock/pack.json"]},
          {"two modules", ["priv/modules/stock/pack.json", "priv/modules/exam/pack.json"]},
          {"upgrade apply", ["lib/letflow/module_upgrade/apply.ex"]},
          {"upgrade plan", ["lib/letflow/modules/upgrade_plan.ex"]},
          {"accepted hashes of a write", ["lib/letflow/definitions/module_writes.ex"]},
          {"module row", ["lib/letflow/modules/tenant_module.ex"]},
          {"released fixture", ["test/fixtures/previous_packs/stock_0_26_0.json"]},
          {"bump fixture", ["test/letflow/modules/stock/pack_bump_fixture.exs"]}
        ],
        event <- ["pull_request", "merge_group"] do
      @tag timeout: 30_000
      test "K1 #{rule} (#{event}): the bump proof is planned, never deferred" do
        {kv, plan, deferred} = select_with_deferred(unquote(paths), unquote(event))
        assert kv["mode"] == "selective", inspect(kv)
        assert Enum.any?(plan, &(plan_path(&1) == @bump_test)), "not in the plan"
        refute @bump_test in deferred
      end
    end

    test "K2: a web-only diff does not reserve the bump proof" do
      {_, plan} = select(["web/src/x.tsx"])
      refute Enum.any?(plan, &(plan_path(&1) == @bump_test))
    end
  end

  # T-2141: files with names matching the old SENSITIVE_LIB_NAME_RE patterns now run selective
  # with global pins instead of full suite.
  test "S3f: ledger_registration.ex uses selective mode with global pins (T-2141)" do
    p = "lib/letflow/modules/ledger_registration.ex"
    {kv, plan} = select([p])
    assert kv["mode"] == "selective", "expected selective, got #{inspect(kv)}"

    assert Enum.any?(
             plan,
             &String.ends_with?(&1, " test/letflow/modules/ledger_registration_test.exs")
           ),
           "ledger_registration_test not in plan"

    assert Enum.any?(
             plan,
             &String.ends_with?(&1, " test/letflow/api/permission_matrix_test.exs")
           ),
           "permission_matrix_test not in plan"
  end

  # T-2691: the whole-tree source scans (the "real tree" scans: a test that reads the whole
  # `lib/` tree and pins it) are MANDATORY for a diff that touches the backend source. As a
  # mere candidate a scan is deferred to the nightly run when the budget is exceeded, and a
  # deferred scan is a scan that does not run: main went red on 0d2bbf8b5 because the stamp
  # opener scan ran only in the extended run, so ~21 non-literal SQL sites merged unseen
  # (T-2689 fixes the sites; this task fixes the selection).
  #
  # The class is every whole-tree reader, including a file that also holds database-backed
  # cases (T-2691 rework): the scan itself is a pure function of the tree, and excluding
  # such a file left a real whole-tree scan (write_handler_registration_surface_test.exs)
  # deferrable, so a forbidden handler caller could merge unseen.
  #
  # A HELPER-BACKED reader is a member too (T-2691 rework 2): its wildcard lives in the
  # scanner it calls and not in the test source, so a literal-only discovery left the scan
  # of the role-scope-grants writers outside the class and its pin unverified.
  @stamp_scan "test/letflow/entities/managed_types/stamp_opener_scan_test.exs"
  @lua_scan "test/letflow/engine/lua_host_no_handler_access_test.exs"
  @scope_scan "test/letflow/entities/scope_all_scan_test.exs"
  @handler_scan "test/letflow/modules/write_handler_registration_surface_test.exs"
  @indirect_scan "test/mix/tasks/letflow.check_role_scope_grants_writers_test.exs"
  @indirect_scan2 "test/mix/tasks/letflow.check_scope_node_paths_writers_test.exs"

  describe "whole-tree source scans (T-2691)" do
    @tag :tmp_dir
    test "T1: a seeded diff that adds a query call site selects the stamp opener scan", %{
      tmp_dir: dir
    } do
      seed =
        seed_tree(dir, "dynamic_sql", %{
          # The scan under test: it carries its own pinned list and does NOT read the whole
          # tree, so only the dynamic-SQL trigger can select it here.
          "test/letflow/entities/managed_types/stamp_opener_scan_test.exs" => """
          defmodule Letflow.Entities.ManagedTypes.StampOpenerScanTest do
            @moduledoc false
            use ExUnit.Case, async: true

            @dynamic_sql_files [
              "lib/letflow/demo/pinned.ex"
            ]
          end
          """,
          "test/letflow/entities/other_test.exs" => """
          defmodule Letflow.Entities.OtherTest do
            use ExUnit.Case, async: true
          end
          """,
          # The seeded diff: a NEW file with a query call site, the shape that merged unseen.
          "lib/letflow/demo/querier.ex" => """
          defmodule Letflow.Demo.Querier do
            def run(sql), do: Repo.query!(sql, [])
          end
          """
        })

      plan = select_in(seed, ["lib/letflow/demo/querier.ex"])
      assert Enum.any?(plan, &String.ends_with?(&1, " " <> @stamp_scan)), inspect(plan)
    end

    @tag :tmp_dir
    test "T2: a seeded diff that touches a pinned file selects the stamp opener scan", %{
      tmp_dir: dir
    } do
      seed =
        seed_tree(dir, "pinned", %{
          "test/letflow/entities/managed_types/stamp_opener_scan_test.exs" => """
          defmodule Letflow.Entities.ManagedTypes.StampOpenerScanTest do
            @moduledoc false
            use ExUnit.Case, async: true

            @dynamic_sql_files [
              "lib/letflow/demo/pinned.ex"
            ]
          end
          """,
          "test/letflow/entities/other_test.exs" => """
          defmodule Letflow.Entities.OtherTest do
            use ExUnit.Case, async: true
          end
          """,
          "lib/letflow/demo/pinned.ex" => """
          defmodule Letflow.Demo.Pinned do
            def value, do: 1
          end
          """
        })

      plan = select_in(seed, ["lib/letflow/demo/pinned.ex"])
      assert Enum.any?(plan, &String.ends_with?(&1, " " <> @stamp_scan)), inspect(plan)
    end

    @tag :tmp_dir
    test "T3: a seeded backend-source diff selects every whole-tree source scan", %{tmp_dir: dir} do
      seed =
        seed_tree(dir, "whole_tree", %{
          # The scan under test reads the whole tree: it is a member of the class, so a
          # backend-source diff reserves it even when the diff touches no query call site.
          # The source lives in a fixture, so that THIS file does not read the whole tree
          # (a test file that does is a member of the class itself).
          "test/letflow/entities/managed_types/stamp_opener_scan_test.exs" =>
            File.read!(
              Path.join([@root, "test", "fixtures", "ci_select_tests", "whole_tree_scan.exs"])
            ),
          "test/letflow/entities/other_test.exs" => """
          defmodule Letflow.Entities.OtherTest do
            use ExUnit.Case, async: true
          end
          """,
          "lib/letflow/demo/plain.ex" => """
          defmodule Letflow.Demo.Plain do
            def value, do: 1
          end
          """
        })

      plan = select_in(seed, ["lib/letflow/demo/plain.ex"])
      assert Enum.any?(plan, &String.ends_with?(&1, " " <> @stamp_scan)), inspect(plan)
    end

    @tag timeout: 300_000
    test "T4: every whole-tree reader is planned and none is deferred, for a backend-source diff" do
      {kv, plan, deferred} = select_with_deferred(["lib/letflow/instances/step_log.ex"])
      assert kv["mode"] == "selective", inspect(kv)

      readers = whole_tree_readers()

      # The class is the whole set of whole-tree readers of the tree, not a spot check.
      assert length(readers) >= 90, "the class is suspiciously small: #{length(readers)} readers"
      assert @handler_scan in readers, "the handler scan is a whole-tree reader"
      assert @stamp_scan in readers, "the stamp opener scan is a whole-tree reader"

      # A helper-backed reader is a member: its wildcard lives in the scanner it calls and
      # not in the test source, so a literal-only discovery left these two out of the
      # class and their pins unverified (T-2691 rework 2).
      assert @indirect_scan in readers, "the role-scope-grants writer scan is not a reader"
      assert @indirect_scan2 in readers, "the scope-node-paths writer scan is not a reader"

      planned = MapSet.new(plan, &plan_path/1)
      deferred_tests = MapSet.new(deferred)

      for test <- readers do
        assert MapSet.member?(planned, test), "#{test} is not in the plan"
        refute MapSet.member?(deferred_tests, test), "#{test} is deferred to the nightly run"
      end
    end

    @tag :tmp_dir
    test "T9: a helper-backed whole-tree reader is a member of the class and is planned", %{
      tmp_dir: dir
    } do
      seed =
        seed_tree(dir, "indirect", %{
          # The helper: a module of lib/ that walks a tree and declares the roots it scans.
          "lib/mix/tasks/letflow.demo_tree_scan.ex" => """
          defmodule Mix.Tasks.Letflow.DemoTreeScan do
            @default_roots ["lib"]

            def scan(roots) do
              Enum.flat_map(roots, fn root ->
                root |> Path.join("**") |> Path.wildcard(match_dot: true)
              end)
            end
          end
          """,
          # The scan under test: its wildcard lives in the helper it calls, not in the test
          # source, so a literal-only discovery does not see it.
          "test/letflow/demo/indirect_scan_test.exs" => """
          defmodule Letflow.Demo.IndirectScanTest do
            use ExUnit.Case, async: true

            alias Mix.Tasks.Letflow.DemoTreeScan, as: Scan

            @default_roots ["lib"]

            test "the tree scans clean" do
              assert Scan.scan(@default_roots) == []
            end
          end
          """,
          "lib/letflow/demo/plain.ex" => """
          defmodule Letflow.Demo.Plain do
            def value, do: 1
          end
          """
        })

      plan = select_in(seed, ["lib/letflow/demo/plain.ex"])

      assert Enum.any?(plan, &String.ends_with?(&1, " test/letflow/demo/indirect_scan_test.exs")),
             inspect(plan)
    end

    @tag :tmp_dir
    test "T10: a whole-tree reader whose root is Path.expand(rel, __DIR__) is a member and is planned",
         %{
           tmp_dir: dir
         } do
      seed =
        seed_tree(dir, "expand_root", %{
          "test/letflow/demo/expand_scan_test.exs" => """
          defmodule Letflow.Demo.ExpandScanTest do
            use ExUnit.Case, async: true

            test "no router calls create_token" do
              root = Path.expand("../../../lib/letflow/demo", __DIR__)
              files = Path.wildcard(Path.join(root, "**/*.{ex,exs}"))
              assert files != []
            end
          end
          """,
          # The same relative form without a recursive glob reads one file: not a member.
          "test/letflow/demo/expand_single_test.exs" => """
          defmodule Letflow.Demo.ExpandSingleTest do
            use ExUnit.Case, async: true

            test "one file" do
              assert File.read!(Path.expand("../../../lib/letflow/demo/plain.ex", __DIR__)) =~ "Plain"
            end
          end
          """,
          "lib/letflow/demo/plain.ex" => """
          defmodule Letflow.Demo.Plain do
            def value, do: 1
          end
          """
        })

      code = """
      import importlib.util, sys
      spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
      s = importlib.util.module_from_spec(spec)
      spec.loader.exec_module(s)
      files = ['test/letflow/demo/expand_scan_test.exs', 'test/letflow/demo/expand_single_test.exs']
      members = s.whole_tree_scan_tests(files, sys.argv[1])
      assert members == {'test/letflow/demo/expand_scan_test.exs'}, members
      print('expand PASS')
      """

      assert {"expand PASS\n", 0} =
               System.cmd("python3", ["-I", "-B", "-c", code, seed],
                 cd: @root,
                 stderr_to_stdout: true
               )
    end

    test "T11: the reserved weight is not charged against the optional per-partition target" do
      code = """
      import importlib.util, os, tempfile, types
      spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
      s = importlib.util.module_from_spec(spec)
      spec.loader.exec_module(s)
      with tempfile.TemporaryDirectory() as tmp:
          scan = os.path.join(tmp, 'test/letflow/demo/scan_test.exs')
          os.makedirs(os.path.dirname(scan))
          open(scan, 'w').write(open('test/fixtures/ci_select_tests/whole_tree_scan.exs').read())
          heavy = os.path.join(tmp, 'test/letflow/demo/x_test.exs')
          open(heavy, 'w').write('defmodule Demo.XTest do\\nend\\n')
          files = ['test/letflow/demo/scan_test.exs', 'test/letflow/demo/x_test.exs']
          # Two partitions of 1000 ms: the reserved scan weighs 900, the optional test 900.
          # Charged against one account the optional test (900 + 900 > 1000) is deferred.
          args = types.SimpleNamespace(root=tmp, shards=2, per_shard=1, target_ms=1000, standard_max_tests=160)
          weights = {'test/letflow/demo/scan_test.exs': 900.0, 'test/letflow/demo/x_test.exs': 900.0}
          lines, _, deferred, _ = s.bounded_plan(files, ['lib/letflow/demo/x.ex'], weights, args, files)
          chosen = [line.split()[1] for line in lines]
          assert 'test/letflow/demo/x_test.exs' in chosen, (chosen, deferred)
          # the whole run's bound still applies to the combined set: a third optional test
          # that would push reserved + optional past 2000 ms is deferred
          extra = os.path.join(tmp, 'test/letflow/demo/y_test.exs')
          open(extra, 'w').write('defmodule Demo.YTest do\\nend\\n')
          files.append('test/letflow/demo/y_test.exs')
          weights['test/letflow/demo/y_test.exs'] = 900.0
          lines, _, deferred, _ = s.bounded_plan(files, ['lib/letflow/demo/x.ex', 'lib/letflow/demo/y.ex'], weights, args, files)
          chosen = [line.split()[1] for line in lines]
          assert sum(weights[t] for t in chosen) <= args.shards * args.target_ms, chosen
      print('optional account PASS')
      """

      assert {"optional account PASS\n", 0} =
               System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
    end

    test "T8: a reserved check is admitted even when it does not fit its partition's budget" do
      code = """
      import importlib.util, os, tempfile, types
      spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
      s = importlib.util.module_from_spec(spec)
      spec.loader.exec_module(s)
      with tempfile.TemporaryDirectory() as tmp:
          # A whole-tree reader: a member of the reserved class, and the only reserved file.
          # The source is the fixture: THIS file must not carry the whole-tree read itself,
          # or it would be a member of the class and its runtime would land in every
          # bounded run.
          scan = os.path.join(tmp, 'test/letflow/demo/scan_test.exs')
          os.makedirs(os.path.dirname(scan))
          open(scan, 'w').write(open('test/fixtures/ci_select_tests/whole_tree_scan.exs').read())
          plain = os.path.join(tmp, 'test/letflow/demo/plain_test.exs')
          open(plain, 'w').write('defmodule Demo.PlainTest do\\nend\\n')
          files = ['test/letflow/demo/scan_test.exs', 'test/letflow/demo/plain_test.exs']
          # Two partitions of 1000 ms each: the reserved file is slower than one partition
          # but fits the whole run's budget.
          args = types.SimpleNamespace(root=tmp, shards=2, per_shard=1, target_ms=1000, standard_max_tests=160)
          weights = {'test/letflow/demo/scan_test.exs': 1500.0, 'test/letflow/demo/plain_test.exs': 500.0}
          lines, _, deferred, reserved = s.bounded_plan(files, ['lib/letflow/demo/x.ex'], weights, args, files)
          chosen = [line.split()[1] for line in lines]
          assert 'test/letflow/demo/scan_test.exs' in chosen, (chosen, deferred)
          assert 'test/letflow/demo/scan_test.exs' not in deferred, deferred
          totals = {}
          for line in lines:
              part, test = line.split()
              totals[part] = totals.get(part, 0) + weights[test]
          # the reserved file overran its partition's target: it was admitted anyway
          assert max(totals.values()) > args.target_ms, totals
          # a reserved set that does not fit the whole run's budget fails the selection
          args.shards, args.per_shard, args.target_ms = 1, 1, 1000
          try:
              s.bounded_plan(files, ['lib/letflow/demo/x.ex'], weights, args, files)
          except ValueError as error:
              assert 'mandatory global check does not fit' in str(error)
          else:
              raise AssertionError('a reserved set over the whole budget must fail the selection')
      print('reserved budget PASS')
      """

      assert {"reserved budget PASS\n", 0} =
               System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
    end

    test "T5: a web-only diff reserves no whole-tree source scan" do
      {_, plan} = select(["web/src/x.tsx"])

      for test <- [@stamp_scan, @lua_scan, @scope_scan, @handler_scan] do
        refute Enum.any?(plan, &String.ends_with?(&1, " " <> test)), "unexpected #{test}"
      end
    end

    test "T6: the dynamic-SQL trigger reads the scan's own pinned list" do
      code = """
      import importlib.util
      spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
      s = importlib.util.module_from_spec(spec)
      spec.loader.exec_module(s)
      pinned = s.dynamic_sql_files('.')
      assert 'lib/letflow/entities/managed_types/stamp.ex' in pinned, sorted(pinned)
      assert 'lib/letflow/tenant_purge.ex' in pinned, sorted(pinned)
      assert s.dynamic_sql_trigger(['lib/letflow/tenant_purge.ex'], '.'), 'a pinned file triggers'
      assert s.dynamic_sql_trigger(['lib/letflow/instances/step_log.ex'], '.'), 'a query call triggers'
      assert not s.dynamic_sql_trigger(['lib/letflow/routers/me.ex'], '.'), 'a plain file does not'
      print('dynamic SQL trigger PASS')
      """

      assert {"dynamic SQL trigger PASS\n", 0} =
               System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
    end

    test "T7: the class is derived from the tree, so a whole-tree scan is a member of it" do
      code = """
      import importlib.util, os, tempfile
      spec = importlib.util.spec_from_file_location('selector', 'scripts/ci_select_tests.py')
      s = importlib.util.module_from_spec(spec)
      spec.loader.exec_module(s)
      files = [p for p in s.tracked('.') if p.startswith('test/') and p.endswith('_test.exs')]
      scans = s.whole_tree_scan_tests(files, '.')
      for expected in ['test/letflow/entities/managed_types/stamp_opener_scan_test.exs',
                       'test/letflow/engine/lua_host_no_handler_access_test.exs',
                       'test/letflow/entities/scope_all_scan_test.exs',
                       'test/letflow/entities/records_scope_all_scan_test.exs']:
          assert expected in scans, (expected, sorted(scans))
      # a whole-tree reader that also holds database-backed cases is a member of the class:
      # the scan itself is a pure function of the tree, and excluding such a file left a
      # real whole-tree scan deferrable (T-2691 rework).
      assert 'test/letflow/modules/write_handler_registration_surface_test.exs' in scans, sorted(scans)
      assert 'test/letflow/record_triggers_test.exs' in scans, sorted(scans)
      # a HELPER-BACKED reader is a member too (T-2691 rework 2): its wildcard lives in the
      # scanner it calls (`Scan.scan(["lib", "priv/modules"])`), not in the test source, so a
      # literal-only discovery left the scan of the role-scope-grants writers outside the
      # class and its pin unverified.
      assert 'test/mix/tasks/letflow.check_role_scope_grants_writers_test.exs' in scans, sorted(scans)
      assert 'test/mix/tasks/letflow.check_scope_node_paths_writers_test.exs' in scans, sorted(scans)
      # the writer/start inventory of G-02 reads every source under lib/ and priv/ through
      # its own helper (`for dir <- ["lib", "priv"]`), so it is a helper-backed reader too.
      assert 'test/letflow/security_probe/g02_writer_start_inventory_test.exs' in scans, sorted(scans)
      # a recursive glob whose `**` is a token of its own is a member too (T-2691 rework 3):
      # each of these walks lib/ (and priv/) through a chain, not a literal `lib/**`.
      for chained in ['test/letflow/service_catalog/writers_guard_test.exs',
                      'test/letflow/entities/field_values_consumers_guard_test.exs',
                      'test/letflow/identity/last_admin_paths_test.exs']:
          assert chained in scans, (chained, sorted(scans))
      # a fixed-depth reader is not recursive: not a member
      assert 'test/letflow/ledger/read_tenancy_test.exs' not in scans, sorted(scans)
      # a scan of a tree outside the backend source is not a member: a backend-source diff
      # cannot break the pin of the handoff tree (the handoff linter scans handoffs/).
      assert 'test/mix/tasks/letflow.lint_handoffs_test.exs' not in scans, sorted(scans)
      # the async-sandbox reachability scan reads the whole TEST tree, and that tree holds
      # test/support/ (the trigger domain), so a change there can break its pin: a member.
      assert 'test/mix/tasks/letflow_check_async_sandbox_reachability_test.exs' in scans, sorted(scans)
      # a scan that lands later is a member of the class on the day it lands. The source is
      # the fixture: THIS file must not carry the whole-tree read itself, or it would be a
      # member of the class and its runtime would land in every bounded run.
      with tempfile.TemporaryDirectory() as tmp:
          source = open('test/fixtures/ci_select_tests/whole_tree_scan.exs').read()
          open(os.path.join(tmp, 'new_scan_test.exs'), 'w').write(source)
          assert s.whole_tree_scan_tests(['new_scan_test.exs'], tmp) == {'new_scan_test.exs'}
      print('whole-tree class PASS')
      """

      assert {"whole-tree class PASS\n", 0} =
               System.cmd("python3", ["-I", "-B", "-c", code], cd: @root, stderr_to_stdout: true)
    end
  end

  # A seeded tree: the selector's own inputs (the script, the path rules) and the files of
  # the seeded diff, tracked by git so the selector sees them as changed files.
  defp seed_tree(dir, name, files) do
    seed = Path.join(dir, name)

    for {path, body} <- files do
      full = Path.join(seed, path)
      File.mkdir_p!(Path.dirname(full))
      File.write!(full, body)
    end

    for script <- ["ci_select_tests.py", "ci_changed_paths.sh"] do
      full = Path.join([seed, "scripts", script])
      File.mkdir_p!(Path.dirname(full))
      File.cp!(Path.join([@root, "scripts", script]), full)
    end

    {_, 0} = System.cmd("git", ["init", "-q"], cd: seed)
    {_, 0} = System.cmd("git", ["add", "-A"], cd: seed)
    seed
  end

  # The selector, run against a seeded tree with a seeded diff.
  defp select_in(seed, changed) do
    plan = Path.join(seed, "plan.txt")

    {out, 0} =
      System.cmd(
        "bash",
        [
          "-c",
          "printf '%s' \"$IN\" | python3 -I -B scripts/ci_select_tests.py \"$@\"",
          "_",
          "--event",
          "merge_group",
          "--plan-out",
          plan
        ],
        cd: seed,
        stderr_to_stdout: true,
        env: [{"IN", Enum.join(changed, "\n") <> "\n"}]
      )

    assert out =~ "mode=selective", out
    if File.exists?(plan), do: File.read!(plan) |> String.split("\n", trim: true), else: []
  end
end
