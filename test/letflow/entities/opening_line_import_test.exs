defmodule Letflow.Entities.OpeningLineImportTest do
  @moduledoc """
  T-4819: the shared part of the opening-line import of the stock and the assets module.

  The two modules wrote the same import twice; the shared part is `Letflow.Entities.OpeningLineImport`
  and the module's own parts (the reference cells, the shape of the line, the write) are passed in
  as a `spec`. This file covers that shared part on its own: the header lookup, the reference cells
  and their order, the draft and org-unit checks, and the write.

  `async: false` (Sandbox `:auto`): the tenant schema is a committed one.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Entities.ExternalRef
  alias Letflow.Entities.OpeningLineImport
  alias Letflow.Entities.Record.Latest
  alias Letflow.TenantFixture

  @sys "erp"
  @line_id "11111111-1111-1111-1111-111111111111"
  @targets %{"u1" => "unit-1", "other" => "unit-9", "r1" => "req-1", "dead" => "dead"}

  setup do
    %{tenant_id: tenant_id, schema_name: schema} =
      TenantFixture.provisioned_tenant!(
        slug_prefix: "t4819-opening",
        display_name: "T-4819 Opening Import Test Tenant"
      )

    %{tenant_id: tenant_id, schema: schema}
  end

  describe "the header" do
    test "the header is found by its external-ref pair", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:ok, %{record_id: @line_id, outcome: :created}} = row(ctx, %{"header_id" => "H1"})
    end

    test "an unknown header is reference_not_found and nothing is written", ctx do
      assert {:error, {:reference_not_found, "header_id"}} = row(ctx, %{"header_id" => "nope"})
    end

    test "an absent or non-text header cell is reference_not_found", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:error, {:reference_not_found, "header_id"}} = row(ctx, %{})
      assert {:error, {:reference_not_found, "header_id"}} = row(ctx, %{"header_id" => 42})
    end

    test "another tenant's header is not this tenant's header", ctx do
      other = TenantFixture.provisioned_tenant!(slug_prefix: "t4819-other", display_name: "Other")
      header!(%{schema: other.schema_name}, "H1", "doc-1")

      assert {:error, {:reference_not_found, "header_id"}} = row(ctx, %{"header_id" => "H1"})
    end
  end

  describe "the reference cells" do
    test "the cells are resolved to the ids of their targets", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:ok, _} = row(ctx, %{"header_id" => "H1", "org_unit_id" => "u1"})
    end

    test "an unknown target is reference_not_found and names its cell", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:error, {:reference_not_found, "org_unit_id"}} =
               row(ctx, %{"header_id" => "H1", "org_unit_id" => "nope"})
    end

    test "an absent required cell is reference_not_found", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:error, {:reference_not_found, "required_id"}} =
               OpeningLineImport.row(
                 ctx.schema,
                 entry(%{"header_id" => "H1", "org_unit_id" => "u1"}),
                 %{actor_id: Ecto.UUID.generate(), dry_run: false},
                 spec(%{}, default_upsert())
               )
    end

    test "a retired target is reference_inactive", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:error, {:reference_inactive, "org_unit_id"}} =
               row(ctx, %{"header_id" => "H1", "org_unit_id" => "dead"})
    end

    test "an absent optional cell is not a refusal", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:ok, _} = row(ctx, %{"header_id" => "H1"})
    end

    test "the first refusal wins: the cells are read in the order of the spec", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:error, {:reference_not_found, "org_unit_id"}} =
               row(ctx, %{"header_id" => "H1", "org_unit_id" => "nope", "item_id" => "gone"})
    end
  end

  describe "the document" do
    test "a header that is not a draft is document_not_draft", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:error, :document_not_draft} =
               row(ctx, %{"header_id" => "H1", "org_unit_id" => "u1"}, %{state: "issued"})
    end

    test "a header that is not an opening is reference_not_found", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:error, {:reference_not_found, "header_id"}} =
               row(ctx, %{"header_id" => "H1", "org_unit_id" => "u1"}, %{kind: "quick_count"})
    end

    test "a row whose org unit is not the document's is org_unit_mismatch", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:error, :org_unit_mismatch} =
               row(ctx, %{"header_id" => "H1", "org_unit_id" => "other"})
    end

    test "a row without an org unit is the document's business", ctx do
      header!(ctx, "H1", "doc-1")

      assert {:ok, _} = row(ctx, %{"header_id" => "H1"})
    end
  end

  describe "the write" do
    test "the line is written with the document, the line and the actor", ctx do
      header!(ctx, "H1", "doc-1")
      actor = Ecto.UUID.generate()
      test_pid = self()

      spec =
        spec(%{}, fn prefix, document_id, line, actor_id ->
          send(test_pid, {:written, prefix, document_id, line, actor_id})
          {:ok, {@line_id, :created}}
        end)

      assert {:ok, %{record_id: @line_id, outcome: :created}} =
               OpeningLineImport.row(
                 ctx.schema,
                 entry(%{"header_id" => "H1", "org_unit_id" => "u1", "required_id" => "r1"}),
                 %{actor_id: actor, dry_run: false},
                 spec
               )

      assert_received {:written, prefix, "doc-1", line, ^actor}
      assert prefix == ctx.schema
      assert line["org_unit_id"] == "unit-1"
    end

    test "a refusal before the write writes nothing", ctx do
      header!(ctx, "H1", "doc-1")
      test_pid = self()

      spec =
        spec(%{}, fn _prefix, _document_id, _line, _actor_id ->
          send(test_pid, :written)
          {:ok, {@line_id, :created}}
        end)

      assert {:error, {:reference_not_found, "org_unit_id"}} =
               OpeningLineImport.row(
                 ctx.schema,
                 entry(%{"header_id" => "H1", "org_unit_id" => "nope"}),
                 %{actor_id: Ecto.UUID.generate(), dry_run: false},
                 spec
               )

      refute_received :written
    end
  end

  # -- helpers ------------------------------------------------------------------------------------

  # The header of the row: a record of the header entity type whose field values carry the
  # external-ref pair of the row and the id of the document it names.
  defp header!(ctx, external_id, document_id) do
    record_id = Ecto.UUID.generate()

    %Latest{}
    |> Latest.insert_changeset(%{
      entity_type: "test_opening",
      record_id: record_id,
      field_values: %{
        "document_id" => document_id,
        "external_ref_system" => @sys,
        "external_ref_id" => external_id
      },
      entity_def_version: "v1",
      last_event_global_seq: 1
    })
    |> Repo.insert!(prefix: ctx.schema)

    record_id
  end

  defp entry(cells) do
    %{
      entity_type: "test_opening_line",
      external_ref: %ExternalRef{system: @sys, id: "R1"},
      field_values: cells
    }
  end

  defp row(ctx, cells, document \\ %{}) do
    OpeningLineImport.row(
      ctx.schema,
      entry(Map.put_new(cells, "required_id", "r1")),
      %{actor_id: Ecto.UUID.generate(), dry_run: false},
      spec(document, default_upsert())
    )
  end

  # The module's own parts, as fakes: the document the header names, the targets of the cells and
  # the write of the line. The cells are read in this order, so the first refusal names its cell.
  defp spec(document, upsert) do
    %{
      header_entity_type: "test_opening",
      refs: [
        {"org_unit_id", resolver(@targets), false},
        {"required_id", resolver(@targets), true},
        {"item_id", resolver(@targets), false}
      ],
      fetch_document: fn _prefix, document_id ->
        {:ok,
         %{kind: "opening", state: "draft", org_unit_id: "unit-1"}
         |> Map.merge(document)
         |> Map.put(:id, document_id)}
      end,
      upsert_line: upsert,
      build_line: fn _prefix, _cells, resolved, _document, _ref -> {:ok, resolved} end
    }
  end

  defp default_upsert do
    fn _prefix, _document_id, _line, _actor_id -> {:ok, {@line_id, :created}} end
  end

  defp resolver(targets) do
    fn _prefix, _system, cell ->
      case Map.get(targets, cell) do
        "dead" -> {:ok, %{"active" => false, "record_id" => "dead"}}
        nil -> {:error, :not_found}
        id -> {:ok, %{"active" => true, "record_id" => id}}
      end
    end
  end
end
