Code.require_file("stock_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.BoundCopyTest do
  @moduledoc """
  T-4690 (B4 of the per-tenant binding, `docs/bp/tenant-process-binding.md` sections 2-3): the stock
  posting resolves the key `stock_receipt` to the tenant's bound copy before it starts and before it
  checks the definition. BC-1 no row: the standard is accepted as before; BC-2 a bound, identical-locked
  copy is accepted by `ensure_active/3` (its locked nodes are compared with the active stamped standard);
  BC-3 a bound copy that is not active is refused, never a fall back to the standard, and `start/8`
  answers `definition_not_active`; BC-4 a bound copy whose locked node was edited is refused;
  BC-5 another tenant without a row still runs the module's own row; BC-6 the bookkeeping ids of the
  key include the copy (`Bindings.ids_for/2`).
  Sandbox `:auto`, hence `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.{Bindings, ProcessDefinition}
  alias Letflow.Modules.Stock.Documents.Posting
  alias Letflow.Repo
  alias Letflow.StockFixture, as: S

  @key "stock_receipt"

  setup do
    ctx = S.setup_oidc!([:a, :b])
    one = S.tenant!("stk-bc1", ctx.names.a)
    two = S.tenant!("stk-bc2", ctx.names.b)
    # the module's rows are drafts until the first lazy activation
    :ok = Posting.ensure_active(one.schema_name, @key, nil)
    %{schema: one.schema_name, other: two.schema_name}
  end

  defp standard!(schema),
    do:
      Repo.one!(from(d in ProcessDefinition, where: d.name == ^@key and d.status == :active),
        prefix: schema
      )

  defp copy!(schema, graph_fun, status \\ :active) do
    standard = standard!(schema)

    %ProcessDefinition{}
    |> Ecto.Changeset.change(%{
      name: "my-copy-#{System.unique_integer([:positive])}",
      version: "1",
      status: status,
      graph: graph_fun.(standard.graph),
      created_by: Ecto.UUID.generate()
    })
    |> Repo.insert!(prefix: schema)
  end

  defp bind!(schema, copy) do
    {:ok, _row} =
      Bindings.bind(
        schema,
        @key,
        %{"definition_id" => copy.id, "based_on_version" => 1, "reason" => "our own approver"},
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )
  end

  defp same(graph), do: graph

  defp edit_locked(%{"nodes" => nodes} = graph) do
    nodes =
      Enum.map(nodes, fn
        %{"attributes" => %{"module_writes" => [line | rest]} = attrs} = node ->
          line = Map.put(line, "args", %{"edited" => true})
          %{node | "attributes" => %{attrs | "module_writes" => [line | rest]}}

        node ->
          node
      end)

    %{graph | "nodes" => nodes}
  end

  test "BC-1 no row: the module's own stamped row is accepted", ctx do
    assert Posting.ensure_active(ctx.schema, @key, nil) == :ok
    assert Bindings.resolve(ctx.schema, @key) == :standard
  end

  test "BC-2 a bound, identical-locked copy is accepted (eligible?/3 holds)", ctx do
    copy = copy!(ctx.schema, &same/1)
    bind!(ctx.schema, copy)

    assert Bindings.eligible?(copy, @key, ctx.schema)
    assert Posting.ensure_active(ctx.schema, @key, nil) == :ok
  end

  test "BC-3 a bound copy that is not active is refused; start answers definition_not_active",
       ctx do
    copy = copy!(ctx.schema, &same/1)
    bind!(ctx.schema, copy)

    copy
    |> Ecto.Changeset.change(%{status: :deprecated})
    |> Repo.update!(prefix: ctx.schema)

    assert Posting.ensure_active(ctx.schema, @key, nil) == :error

    assert Posting.start(
             ctx.schema,
             @key,
             "stock-bc",
             Ecto.UUID.generate(),
             Ecto.UUID.generate(),
             %{},
             Ecto.UUID.generate()
           ) ==
             {:error, :definition_not_active}
  end

  test "BC-4 a copy with an edited locked node is not eligible", ctx do
    copy = copy!(ctx.schema, &same/1)
    bind!(ctx.schema, copy)

    # the graph is edited after the bind (the bind route checks the draft; the module re-checks at run)
    copy
    |> Ecto.Changeset.change(%{graph: edit_locked(copy.graph)})
    |> Repo.update!(prefix: ctx.schema)

    locked? =
      Enum.any?(
        copy.graph["nodes"],
        &match?(%{"attributes" => %{"module_writes" => [_ | _]}}, &1)
      )

    assert locked?, "the stock_receipt standard carries a module_writes node"
    assert Posting.ensure_active(ctx.schema, @key, nil) == :error
  end

  test "BC-5 another tenant without a row still runs the module's own row", ctx do
    copy = copy!(ctx.schema, &same/1)
    bind!(ctx.schema, copy)

    assert Bindings.resolve(ctx.other, @key) == :standard
    assert Posting.ensure_active(ctx.other, @key, nil) == :ok
    assert {:bound, %{id: id}} = Bindings.resolve(ctx.schema, @key)
    assert id == copy.id
  end

  test "BC-6 the bookkeeping ids of the key include the bound copy", ctx do
    assert Bindings.ids_for(ctx.schema, @key) == []
    copy = copy!(ctx.schema, &same/1)
    bind!(ctx.schema, copy)
    assert Bindings.ids_for(ctx.schema, @key) == [copy.id]
  end
end
