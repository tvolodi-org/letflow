defmodule Letflow.Modules.Stock.BatchHandlersTest do
  @moduledoc """
  MES-S1 (decision 0087 D1, D7): handler-level negative tests of the two batch handlers
  `post_batch_consume` and `post_batch_produce`, and the reachability scan (the only caller of
  the causes outside `stock` is `mes_core`, REQ-929). No database: a context that is not a handler
  context never reaches a write.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Stock.Handlers

  @batch "99999999-9999-4999-8999-999999999999"

  defp args(cause) do
    %{
      "document_id" => "d",
      "document_type" => "mes.batch",
      "version_no" => 1,
      "org_unit_id" => "u",
      "mark" => "posted",
      "posting" => %{"cause" => cause, "lines" => [], "related_document_id" => @batch}
    }
  end

  test "T-MES-3: post_document refuses both batch causes" do
    for cause <- ["batch_consume", "batch_produce"] do
      assert Handlers.post_document(Ecto.Multi.new(), nil, args(cause)) ==
               {:error, :invalid_arguments}
    end
  end

  test "T-MES-4: each batch handler refuses the other's cause and every other cause" do
    m = Ecto.Multi.new()

    for cause <- ["batch_produce", "receipt", "issue", "count_difference", "reversal"] do
      assert Handlers.post_batch_consume(m, nil, args(cause)) == {:error, :invalid_arguments}
    end

    for cause <- ["batch_consume", "receipt", "issue", "count_difference", "reversal"] do
      assert Handlers.post_batch_produce(m, nil, args(cause)) == {:error, :invalid_arguments}
    end

    assert Handlers.post_batch_consume(m, nil, %{}) == {:error, :invalid_arguments}
    assert Handlers.post_batch_produce(m, nil, %{}) == {:error, :invalid_arguments}
  end

  test "T-MES-4b: reverse_document refuses a batch posting" do
    for cause <- ["batch_consume", "batch_produce"] do
      assert Handlers.reverse_document(Ecto.Multi.new(), nil, args(cause)) ==
               {:error, :invalid_arguments}
    end
  end

  test "T-MES-5: without an instance start of its own context nothing is posted" do
    m = Ecto.Multi.new()

    assert Handlers.post_batch_consume(m, nil, args("batch_consume")) ==
             {:error, :not_permitted}

    assert Handlers.post_batch_produce(m, nil, args("batch_produce")) ==
             {:error, :not_permitted}
  end

  test "T-MES-6: the batch causes are named only by the stock module, the mes_core movements (REQ-929) and trace (REQ-932), the web labels and tests" do
    hits =
      "lib/**/*.ex"
      |> Path.wildcard()
      |> Enum.filter(fn path ->
        text = File.read!(path)
        String.contains?(text, "batch_consume") or String.contains?(text, "batch_produce")
      end)
      |> Enum.sort()

    assert hits == [
             "lib/letflow/modules/mes_core/batch_movements.ex",
             "lib/letflow/modules/mes_core/trace.ex",
             "lib/letflow/modules/stock/handlers.ex",
             "lib/letflow/modules/stock/ledger_policy/declare.ex",
             "lib/letflow/modules/stock/posting_guard.ex",
             "lib/letflow/modules/stock/stock.ex"
           ]

    # only the mes_core pack (REQ-929) calls the handlers (the module_writes lines live in the packs)
    for pack <- Path.wildcard("priv/modules/*/pack.json") -- ["priv/modules/mes_core/pack.json"] do
      text = File.read!(pack)
      refute text =~ "post_batch_consume", pack
      refute text =~ "post_batch_produce", pack
    end

    # no route policy of the stock module takes a cause from the client for these two
    for {_method, _path, _perm} = route <-
          Letflow.Modules.Catalog.route_policies_of(Letflow.Modules.Stock.manifest()) do
      refute inspect(route) =~ "batch_"
    end
  end

  test "T-MES-7 (D7): both batch heads post through the same run/7 path that IB-6 proves cross-tenant" do
    source = File.read!("lib/letflow/modules/stock/handlers.ex")

    for {head, cause} <- [
          {"post_batch_consume", "batch_consume"},
          {"post_batch_produce", "batch_produce"}
        ] do
      assert source =~
               ~r/def #{head}\(multi, ctx, %\{"posting" => %\{"cause" => "#{cause}"\}\} = args\),\s+do: run\(multi, ctx, args, "posted", \[\], false\)/
    end
  end
end
