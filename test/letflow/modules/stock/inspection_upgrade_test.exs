Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.InspectionUpgradeTest do
  @moduledoc """
  T-3453: the inspection types came without a stock version bump, so the manifest hash moved at the
  same version. A tenant installed by the build BEFORE them (same version, old hash, no tables, no
  document type) is refused its open approval until it upgrades; the real upgrade routes bring the
  types and the same approval then posts.
  Committed tenants, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Documents.DocumentType
  alias Letflow.Entities.EntityDefinition
  alias Letflow.ModuleWritesFixture, as: Mw
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.ManifestHash
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockPostingFixture, as: P

  @moduletag timeout: 240_000
  @new ~w(stock_inspection stock_inspection_line)

  setup do
    P.setup!([:a])
  end

  # Makes the install look like one of the build before the types: its hash on the module row and on
  # the definition stamps, no inspection definitions, tables or document type.
  defp strip_to_old_install!(ctx) do
    manifest = Letflow.Modules.Stock.manifest()

    old_hash =
      ManifestHash.compute(%{
        manifest
        | manages_entity_types: manifest.manages_entity_types -- @new,
          scope_declarations: Map.drop(manifest.scope_declarations, @new)
      })

    guarded = ~w(document_types entity_definitions process_definitions)

    for t <- guarded,
        do: Repo.query!(~s|ALTER TABLE "#{ctx.schema}".#{t} DISABLE TRIGGER USER|)

    try do
      Repo.delete_all(from(t in DocumentType, where: t.key == "stock_inspection"),
        prefix: ctx.schema
      )

      Repo.delete_all(from(d in EntityDefinition, where: d.name in ^@new), prefix: ctx.schema)

      Repo.update_all(
        from(d in ProcessDefinition, where: not is_nil(d.owner_manifest_hash)),
        [set: [owner_manifest_hash: old_hash]],
        prefix: ctx.schema
      )
    after
      for t <- guarded,
          do: Repo.query!(~s|ALTER TABLE "#{ctx.schema}".#{t} ENABLE TRIGGER USER|)
    end

    for t <- Enum.reverse(@new), do: Repo.query!(~s|DROP TABLE "#{ctx.schema}"."entity_#{t}"|)

    Repo.query!(
      "DELETE FROM entity_column_promotions WHERE tenant_id = $1 AND entity_type = ANY($2)",
      [Ecto.UUID.dump!(ctx.a.tenant_id), @new]
    )

    Mw.set_installed_hash!(ctx.schema, "stock", old_hash)

    old_hash
  end

  defp api(method, path, token, body) do
    Plug.Test.conn(method, "/api/v1" <> path, Jason.encode!(body))
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> Letflow.Router.call(Letflow.Router.init([]))
  end

  test "U-1 the same-version upgrade brings the type; the open receipt approval still posts",
       ctx do
    # open work of the old build: an issued receipt waiting on its approval
    receipt = P.issue!(ctx)
    task = P.pending_task(ctx, receipt["id"], "post")
    old_hash = strip_to_old_install!(ctx)
    {:ok, new_hash} = Catalog.manifest_hash("stock")
    assert new_hash != old_hash

    body = %{
      "receipt_document_id" => receipt["id"],
      "lines" => [
        %{"line_no" => 1, "damaged_quantity" => "1"},
        %{"line_no" => 2, "damaged_quantity" => "0"}
      ]
    }

    # before the upgrade: no inspection, and the open approval is refused until the tenant upgrades
    D.request(:post, "/inspections", ctx.tok_a, body) |> P.status!(409)
    assert {:error, _upgrade_required} = P.complete(ctx, task)

    plan = api(:post, "/tenant/modules/stock/upgrade/plan", ctx.tok_a, %{}) |> P.status!(200)
    assert plan["upgrade_path_available"] == true
    assert plan["up_to_date"] == false
    assert plan["from_version"] == plan["to_version"]
    # nothing but Class A additions: the boot upgrade (when its flag is on) may apply it by itself
    assert plan["applicable_on_boot"] == true

    applied =
      api(:post, "/tenant/modules/stock/upgrade", ctx.tok_a, %{
        "plan_hash" => plan["plan_hash"],
        "rationale" => "T-3453 inspection document type"
      })
      |> P.status!(200)

    assert applied["state"] == "done"
    row = Repo.get_by!(TenantModule, [module_id: "stock"], prefix: ctx.schema)
    assert row.manifest_hash == new_hash
    assert old_hash in row.accepted_manifest_hashes

    assert P.post_and_complete!(ctx, receipt["id"])["state"] == "posted"
    D.request(:post, "/inspections", ctx.tok_a, body) |> P.status!(201)
  end
end
