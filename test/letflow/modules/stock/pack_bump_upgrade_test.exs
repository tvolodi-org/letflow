Code.require_file("posting_fixture.exs", __DIR__)
Code.require_file("pack_bump_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.PackBumpUpgradeTest do
  @moduledoc """
  T-3287: a tenant that HOLDS stock data takes a stock pack version bump. On the previous release
  (`test/fixtures/previous_packs/stock_<@released>.json`, installed through `Installs`) the tenant
  has a draft receipt and an issued receipt whose `stock_receipt` instance waits on its `post`
  approval. Then the build changes and the tenant is upgraded through the real routes (`POST
  .../tenant/modules/stock/upgrade/plan` and `.../upgrade`); documents and tasks go through the full
  router with a bearer token.

  THE HARD CHECK of every stock pack bump is `assert_old_hash_accepted!/2`: after the upgrade the
  previous manifest hash is in `tenant_modules.accepted_manifest_hashes`, without which every open
  approval of the previous pack is refused.

  Which bump is played:

  - compiled stock version == `@released` (no bump on this branch; `H1` then also requires the
    compiled pack to equal the released fixture): a TEST-ONLY bump (module
    `0.26.1`, pack `0.2.1`, `stock_receipt` `1.0.1` = the released graph plus one step). It is
    never shipped (`Letflow.StockPackBumpFixture`);
  - compiled stock version != `@released`: the REAL compiled build is the target, so a real bump is
    proven from the previous release with no change of the test body. `H1` fails until `@tested_target`
    names the new version. When the bump after it comes, replace the fixture by the pack of the then
    previous release and move `@released`.

  Limit (named): the "previous release" is the released pack file under today's code and handler
  registrations with the released version number. Committed tenants, Sandbox `:auto`, `async: false`
  (the module swap is VM-global).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Entities.Definitions
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.ModuleWritesFixture, as: Mw
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.StockPackBumpFixture, as: Bump
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.TenantProvisioning

  @released "0.26.0"
  @tested_target "0.30.0"
  @test_only "0.26.1"
  @released_pack Path.expand("../../../fixtures/previous_packs/stock_0_26_0.json", __DIR__)

  # T-4598 / BP-STOCK-01 slice S1: the two types the new pack adds; the released pack holds none.
  @new_types ~w(stock_conclusion stock_conclusion_item)

  setup do
    released = @released_pack |> File.read!() |> Jason.decode!()
    compiled = Bump.compiled_manifest()
    swap_to_released!(released, compiled)
    ctx = P.setup!([:a])
    {:ok, old_hash} = Catalog.manifest_hash("stock")
    assert %{version: @released, manifest_hash: ^old_hash} = row(ctx.schema)

    Map.merge(ctx, %{released: released, compiled: compiled, old_hash: old_hash})
  end

  # -- the builds ------------------------------------------------------------------------

  defp swap_to_released!(released, compiled) do
    names = Enum.map(released["entity_definitions"], & &1["name"])

    Bump.swap!(%{
      version: @released,
      pack: Bump.pack_path!(released),
      manages_entity_types: Enum.filter(compiled.manages_entity_types, &(&1 in names))
    })
  end

  # "Deploy" the next build. Returns the pack document that build ships.
  defp deploy_bump!(%{compiled: %{version: @released}} = ctx, overrides \\ %{}) do
    document = Bump.test_only_bump(ctx.released)

    Bump.swap!(Map.merge(%{version: @test_only, pack: Bump.pack_path!(document)}, overrides))

    document
  end

  defp deploy_target!(%{compiled: %{version: @released}} = ctx), do: deploy_bump!(ctx)

  defp deploy_target!(ctx) do
    Bump.restore!()
    compiled_pack!(ctx)
  end

  # The pack document the compiled build ships.
  defp compiled_pack!(ctx) do
    path = Path.join(Application.app_dir(:letflow, "priv"), ctx.compiled.pack)
    path |> File.read!() |> Jason.decode!()
  end

  # -- routes and reads ------------------------------------------------------------------

  defp api(method, path, tok, body \\ nil) do
    conn =
      case body do
        nil -> Plug.Test.conn(method, "/api/v1" <> path)
        body -> Plug.Test.conn(method, "/api/v1" <> path, Jason.encode!(body))
      end

    conn
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> tok)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> Letflow.Router.call(Letflow.Router.init([]))
  end

  defp claim!(ctx, task),
    do: api(:post, "/tasks/#{task.id}/claim", ctx.tok_a, %{}) |> P.status!(200)

  defp complete(ctx, task),
    do: api(:post, "/tasks/#{task.id}/complete", ctx.tok_a, %{"output_variables" => %{}})

  # plan, then upgrade, as the tenant administrator.
  defp upgrade!(ctx) do
    plan =
      api(:post, "/tenant/modules/stock/upgrade/plan", ctx.tok_a, %{}) |> P.status!(200)

    assert plan["upgrade_path_available"] == true, inspect(plan["path_error"])
    assert plan["from_version"] == @released

    applied =
      api(:post, "/tenant/modules/stock/upgrade", ctx.tok_a, %{
        "plan_hash" => plan["plan_hash"],
        "rationale" => "T-3287 stock pack bump"
      })
      |> P.status!(200)

    assert applied["state"] == "done"
    {plan, applied}
  end

  defp row(schema), do: Repo.get_by!(TenantModule, [module_id: "stock"], prefix: schema)

  defp assert_old_hash_accepted!(ctx, applied) do
    from_to = "stock #{applied["from_version"]} -> #{applied["to_version"]}"

    assert applied["failing_definitions"] == [],
           "#{from_to}: definitions of the previous pack fail activation: " <>
             inspect(applied["failing_definitions"])

    assert ctx.old_hash in row(ctx.schema).accepted_manifest_hashes,
           "#{from_to}: the previous manifest hash is missing from " <>
             "tenant_modules.accepted_manifest_hashes; open approvals of the previous pack " <>
             "would be refused"

    assert applied["accepted_hash_appended"] == true
  end

  # The definition an instance runs on: {definition row, projection, pinned snapshot graph}.
  defp instance(ctx, instance_id) do
    projection = Repo.get!(InstanceProjection, instance_id, prefix: ctx.schema)

    definition =
      Repo.get!(ProcessDefinition, projection.definition_id, prefix: ctx.schema)

    snapshot =
      Repo.get_by!(InstanceDefinitionSnapshot, [instance_id: instance_id], prefix: ctx.schema)

    {definition, projection, snapshot.graph}
  end

  defp tasks(ctx, instance_id) do
    Repo.all(
      from(t in Task, where: t.instance_id == ^instance_id, order_by: t.inserted_at),
      prefix: ctx.schema
    )
  end

  # On the previous release: two open drafts and two issued receipts waiting on their approval.
  defp open_work!(ctx) do
    drafts = for _ <- 1..2, do: P.get!(ctx, P.save!(ctx)["id"])
    running = for _ <- 1..2, do: running_receipt!(ctx)
    assert Enum.all?(drafts, &(&1["state"] == "draft"))
    %{drafts: drafts, running: running}
  end

  defp running_receipt!(ctx) do
    issued = P.issue!(ctx)
    task = P.pending_task(ctx, issued["id"], "post")
    {definition, projection, graph} = instance(ctx, task.instance_id)
    assert issued["state"] == "issued"
    assert definition.version == "1.0.0"
    assert definition.owner_manifest_hash == ctx.old_hash
    assert projection.status == :active
    claim!(ctx, task)
    %{doc: issued, task: task, definition: definition, graph: graph}
  end

  # The open approval answers 200 (no 409) and the instance finishes on the version it started on.
  defp finish_on_own_version!(ctx, run) do
    complete(ctx, run.task) |> P.status!(200)
    assert_posted!(ctx, run.doc["id"])
    {definition, projection, graph} = instance(ctx, run.task.instance_id)
    assert projection.status == :completed
    assert {definition.id, definition.version} == {run.definition.id, "1.0.0"}
    assert graph == run.graph
    assert Enum.map(tasks(ctx, run.task.instance_id), & &1.node_id) == ["post"]
  end

  defp assert_posted!(ctx, id) do
    assert P.get!(ctx, id)["state"] == "posted"
    assert P.counts(ctx, id) == %{entries: %{"receipt" => 1}, marks: 1}
  end

  # Issues an open draft and returns its approval task with the definition it started on.
  defp issue_draft!(ctx, draft) do
    P.req(ctx, :post, draft["id"], "issue") |> P.status!(200)
    task = P.pending_task(ctx, draft["id"], "post")
    {definition, _projection, graph} = instance(ctx, task.instance_id)
    claim!(ctx, task)
    {task, definition, graph}
  end

  defp pack_graph(document, key) do
    Enum.find(document["definitions"], &(&1["process_key"] == key))["graph"]
  end

  # -- the tests -------------------------------------------------------------------------

  test "H1 the proven target is the compiled stock version", ctx do
    assert ctx.compiled.version == @tested_target,
           "stock was bumped to #{ctx.compiled.version}: run this file (it upgrades " <>
             "#{@released} -> the compiled build, with open work and the accepted-hash check), " <>
             "then set @tested_target to it"

    # No version bump: the compiled pack is not played by the tests below (they play the
    # test-only bump of the released fixture), so it must still BE the released pack.
    if ctx.compiled.version == @released do
      assert compiled_pack!(ctx) == ctx.released,
             "#{ctx.compiled.pack} differs from the released pack of stock #{@released}: " <>
               "bump the stock module version so this file upgrades to the changed pack"
    end
  end

  @tag timeout: 120_000
  test "B1 open drafts and running approvals survive the bump; new starts take the new definition",
       ctx do
    %{drafts: [draft_a, draft_b], running: [run_a, run_b]} = work = open_work!(ctx)
    target = deploy_target!(ctx)

    # The documented rule between deploy and upgrade (REQ-771): 409 upgrade_required, no write.
    before = complete(ctx, run_a.task) |> P.status!(409)
    assert before["code"] == "upgrade_required", inspect(before)
    assert P.counts(ctx, run_a.doc["id"]) == %{entries: %{}, marks: 0}

    {plan, applied} = upgrade!(ctx)
    assert Enum.all?(plan["stamped_definitions"], & &1["passes_activation"])
    assert_old_hash_accepted!(ctx, applied)

    # The open documents are intact.
    for doc <- work.drafts, do: assert(P.get!(ctx, doc["id"]) == doc)
    for run <- work.running, do: assert(P.get!(ctx, run.doc["id"])["state"] == "issued")

    finish_on_own_version!(ctx, run_a)

    # OBSERVED PRODUCT DEFECT (T-3287), pinned as it is: the upgrade seeds the new definitions
    # but activates NONE of them -- `Apply` runs `EnsureSeeds` before it writes the new manifest
    # hash on the module row, so each new draft fails the activation check inside the apply. A
    # start right after the upgrade still runs the OLD definition. The task that fixes it turns
    # the three assertions below into "new definition", and drops the ensure-seeds call.
    assert applied["seeds"]["process_activated"] == []
    {task, definition, _graph} = issue_draft!(ctx, draft_a)
    assert definition.id == run_a.definition.id
    complete(ctx, task) |> P.status!(200)
    assert_posted!(ctx, draft_a["id"])

    # The product's own route that activates them (docs/runbooks/production-readiness.md).
    seeded =
      api(:post, "/tenant/modules/stock/ensure-seeds", ctx.tok_a, %{}) |> P.status!(200)

    activated = Enum.map(seeded["process_activated"], &hd(String.split(&1, "@")))
    assert Enum.sort(activated) == Enum.sort(Enum.map(target["definitions"], & &1["process_key"]))
    assert seeded["process_activation_needed"] == []

    # An approval that is still open when the new version is ACTIVE also finishes on its own.
    finish_on_own_version!(ctx, run_b)

    # The second open draft is still postable, and its start takes the new definition.
    {task, definition, graph} = issue_draft!(ctx, draft_b)
    assert definition.id != run_a.definition.id
    assert definition.owner_manifest_hash == row(ctx.schema).manifest_hash
    assert definition.status == :active

    assert OwnerStamp.graph_hash(graph) ==
             OwnerStamp.graph_hash(pack_graph(target, "stock_receipt"))

    complete(ctx, task) |> P.status!(200)
    assert_posted!(ctx, draft_b["id"])

    if ctx.compiled.version == @released do
      assert definition.version == "1.0.1"

      [_post, extra] = tasks(ctx, task.instance_id)
      assert {extra.node_id, extra.status} == {"acknowledge", :pending}
      claim!(ctx, extra)
      complete(ctx, extra) |> P.status!(200)
      assert {_, %{status: :completed}, _} = instance(ctx, task.instance_id)
    end

    assert_definition_health!(ctx, target)
  end

  # The rule of scripts/uat/definition_report.py over the same route: every stock definition name
  # has an ACTIVE row and every ACTIVE row is stamped stock (verdict "ok", never "dead-newest").
  defp assert_definition_health!(ctx, target) do
    list = api(:get, "/definitions?page_size=100", ctx.tok_a) |> P.status!(200)
    assert list["next_cursor"] in [nil, ""]

    by_name =
      list["items"]
      |> Enum.filter(&String.starts_with?(&1["name"], "stock"))
      |> Enum.group_by(& &1["name"])

    assert Enum.sort(Map.keys(by_name)) ==
             Enum.sort(Enum.map(target["definitions"], & &1["process_key"]))

    for {name, rows} <- by_name do
      active = Enum.filter(rows, &(String.upcase(&1["status"]) == "ACTIVE"))
      assert [%{"owner_module" => "stock"}] = active, "#{name}: not ok: #{inspect(rows)}"
    end
  end

  @tag timeout: 120_000
  test "H2 the upgrade brings the two conclusion types of the new pack", ctx do
    # the released pack (0.26.0) holds no conclusion type: the tenant has none before the upgrade
    refute Enum.any?(ctx.released["entity_definitions"], &(&1["name"] in @new_types))

    deploy_target!(ctx)
    {_plan, applied} = upgrade!(ctx)
    assert applied["state"] == "done"

    for name <- @new_types do
      assert {:ok, active} = Definitions.get_active_definition_by_name(name, ctx.schema)
      assert active.status == :active

      assert {:ok, table} = TenantProvisioning.table_name_for_entity_type(name)
      assert TenantProvisioning.entity_table_exists?(ctx.schema, table)
    end
  end

  @tag timeout: 120_000
  test "N1 the same bump without the accepted hash refuses the open approval", ctx do
    run = running_receipt!(ctx)
    deploy_target!(ctx)
    {_plan, applied} = upgrade!(ctx)
    Mw.set_accepted_hashes!(ctx.schema, "stock", [])

    error =
      assert_raise ExUnit.AssertionError, fn -> assert_old_hash_accepted!(ctx, applied) end

    assert error.message =~ "the previous manifest hash is missing"
    assert_refused!(ctx, run)
  end

  @tag timeout: 120_000
  test "N2 a bump whose handler no longer takes the old definitions gets no accepted hash",
       ctx do
    # Test-only target in every mode: post_document gains a required argument.
    run = running_receipt!(ctx)
    Bump.restore!()

    handlers =
      Enum.map(Bump.compiled_manifest().write_handlers, fn
        %{name: "post_document"} = handler ->
          %{handler | args: Map.put(handler.args, "t3287_new_arg", %{required: true})}

        other ->
          other
      end)

    deploy_bump!(%{ctx | compiled: %{ctx.compiled | version: @released}}, %{
      write_handlers: handlers
    })

    {plan, applied} = upgrade!(ctx)
    refute Enum.all?(plan["stamped_definitions"], & &1["passes_activation"])
    assert applied["accepted_hash_appended"] == false

    assert Enum.any?(applied["failing_definitions"], fn definition ->
             definition["name"] == "stock_receipt" and
               "module_write_arg_missing" in definition["violation_codes"]
           end)

    assert row(ctx.schema).accepted_manifest_hashes == []

    assert_raise ExUnit.AssertionError, ~r/fail activation/, fn ->
      assert_old_hash_accepted!(ctx, applied)
    end

    assert_refused!(ctx, run)
  end

  # The refusal an administrator sees on an open approval whose old hash is not accepted:
  # 403, not the 409 of the deploy-to-upgrade window.
  defp assert_refused!(ctx, run) do
    body = complete(ctx, run.task) |> P.status!(403)
    assert body == %{"error" => "write_not_permitted", "line_index" => 0}
    assert P.get!(ctx, run.doc["id"])["state"] == "issued"
    assert P.counts(ctx, run.doc["id"]) == %{entries: %{}, marks: 0}
    assert {_, %{status: :active}, _} = instance(ctx, run.task.instance_id)
  end
end
