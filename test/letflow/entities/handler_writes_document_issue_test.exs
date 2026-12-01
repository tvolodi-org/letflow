defmodule Letflow.Entities.HandlerWritesDocumentIssueTest do
  @moduledoc """
  T-3095: the one document write of a module handler,
  `HandlerWrites.create_and_issue_document/3`, through real HUMAN_TASK completions of the
  `fixture_ledger_post` handler `issue_doc`, and the internal
  `Documents.create_issued_for_module/4`. `async: false`: module installs run DDL.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Documents
  alias Letflow.Documents.Document
  alias Letflow.Documents.DocumentVersion
  alias Letflow.Entities.HandlerContext
  alias Letflow.Entities.HandlerWrites
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.StepWrites
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.ScopeNodePaths

  @own "fxdoc_own"
  @foreign "fxdoc_foreign"
  @unlisted "fxdoc_unlisted"

  defp tenant!(slug) do
    ctx = PFx.case!(slug, [PFx.line("plain")])
    actor = ctx.completer.id

    for {key, owner} <- [
          {@own, "fixture_ledger_post"},
          {@foreign, "another_module"},
          {@unlisted, "fixture_ledger_post"}
        ] do
      attrs = %{
        key: key,
        owner_module: owner,
        numbering_scope: :year,
        number_prefix: "FX",
        number_pad: 4,
        legal_entity_required: false,
        declared_fields: %{}
      }

      {:ok, _} = Documents.register_type(ctx.schema, attrs, %{actor_id: actor})
    end

    unit = Ecto.UUID.generate()
    {:ok, _} = ScopeNodePaths.write({:insert, unit, nil}, ctx.schema)
    Map.merge(ctx, %{actor: actor, unit: unit})
  end

  defp complete(ctx, type, unit) do
    line = %{
      "module" => "fixture_ledger_post",
      "handler" => "issue_doc",
      "args" => %{"type" => %{"const" => type}, "unit" => %{"const" => unit}}
    }

    ctx |> PFx.more_task!([line]) |> PFx.complete()
  end

  defp documents(ctx), do: Repo.all(Document, prefix: ctx.schema)

  defp notes(ctx) do
    from(r in Latest, where: r.entity_type == "fxlp_note", select: r.field_values)
    |> Repo.all(prefix: ctx.schema)
  end

  test "DI-1 one issued document with the ids the platform told the handler" do
    ctx = tenant!("t3095-doc-ok")

    assert {:ok, _} = complete(ctx, @own, ctx.unit)

    assert [%Document{number: 1, type_key: @own} = document] = documents(ctx)
    version = Repo.get!(DocumentVersion, document.current_version, prefix: ctx.schema)
    assert %{status: :issued, version_no: 1, content: %{"amount" => 1}} = version
    assert version.issued_by == ctx.actor

    assert [%{"note" => note}] = notes(ctx)

    assert Jason.decode!(note) == %{
             "document_id" => document.id,
             "version_id" => version.id,
             "version_no" => 1
           }
  end

  test "DI-2 an unlisted type, another module's type and an unusable unit write nothing" do
    ctx = tenant!("t3095-doc-refused")

    assert {:error, {:entity_write_refused, 0, :validation_failed}} =
             complete(ctx, @unlisted, ctx.unit)

    assert {:error, _internal} = complete(ctx, @foreign, ctx.unit)
    assert {:error, _refused} = complete(ctx, @own, Ecto.UUID.generate())

    assert documents(ctx) == []
    assert notes(ctx) == []
  end

  test "DI-3 a call outside a handler call, or with a forged context, is refused" do
    command = %{type_key: @own, issuing_org_unit_id: Ecto.UUID.generate(), content: %{}}

    forged =
      struct(HandlerContext, %{
        prefix: "tenant_x",
        handler: %{module_id: "fixture_ledger_post", name: "issue_doc", targets: []}
      })

    assert HandlerWrites.create_and_issue_document(Ecto.Multi.new(), forged, command) ==
             {:error, :invalid_write_command}
  end

  test "DI-4 the transaction's lock and statement timeouts are put back after the issue" do
    ctx = tenant!("t3095-doc-timeouts")

    settings = fn ->
      Repo.query!("SELECT current_setting('lock_timeout'), current_setting('statement_timeout')").rows
    end

    {:ok, {before, after_issue}} =
      Repo.transaction(fn ->
        Repo.query!("SET LOCAL lock_timeout = '4s'")
        Repo.query!("SET LOCAL statement_timeout = '5s'")
        before = settings.()

        attrs = %{
          document_id: Ecto.UUID.generate(),
          version_id: Ecto.UUID.generate(),
          type_key: @own,
          issuing_org_unit_id: ctx.unit,
          content: %{"amount" => 1}
        }

        assert {:ok, %{document: %{number: 1}}} =
                 StepWrites.keeping_timeouts(fn ->
                   Documents.create_issued_for_module(
                     ctx.schema,
                     "fixture_ledger_post",
                     attrs,
                     ctx.actor
                   )
                 end)

        {before, settings.()}
      end)

    assert after_issue == before
  end

  test "DI-6 HandlerWrites issues a document only through StepWrites.keeping_timeouts/1" do
    source = File.read!("lib/letflow/entities/handler_writes.ex")

    assert source =~
             ~r/StepWrites\.keeping_timeouts\(fn ->\s+Documents\.create_issued_for_module\(/
  end

  test "DI-5 Documents.create_issued_for_module/4 is called only from HandlerWrites under lib/" do
    hits =
      for path <- Path.wildcard("lib/**/*.ex"),
          path != "lib/letflow/documents.ex",
          String.contains?(File.read!(path), "create_issued_for_module"),
          do: path

    assert hits == ["lib/letflow/entities/handler_writes.ex"]
  end
end
