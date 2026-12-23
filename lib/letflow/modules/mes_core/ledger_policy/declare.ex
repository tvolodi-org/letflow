defmodule Letflow.Modules.MesCore.LedgerPolicy do
  @moduledoc """
  REQ-928 (MES M4a, decision 0087 D1a): the pure posting policy of the `mes_core` batch event
  register. It accepts only the two batch-event causes, `consumed` and `produced`, and turns a
  command into exactly ONE leg that counts ONE event (`quantity` 1, unit `event`), keyed by the
  batch record and the event word. The register holds no stock quantity: no sku, lot, location or
  stock unit can reach a leg, and any other command key (a `legs`, `lines` or `quantity` of the
  caller) is ignored.

  Command keys (atom keys): `cause`, `batch_record_id` (uuid), `document_type`, `document_id`,
  `client_op_id`. The batch also travels as `related_document_id`. A refusal is
  `{:error, {:invalid_posting, %{leg_no: 1}}}`.

  Uses `Letflow.Ledger.Policy` only (the allowlist scan of `mix letflow.check_boundaries`).
  """

  @behaviour Letflow.Ledger.Policy

  alias Letflow.Ledger.Policy

  @events %{"consumed" => "consume", "produced" => "produce"}

  @impl Letflow.Ledger.Policy
  def declare(command, _registration) when is_map(command) do
    with cause when is_binary(cause) <- Map.get(command, :cause),
         {:ok, event} <- Map.fetch(@events, cause),
         {:ok, batch} <- Policy.uuid(Map.get(command, :batch_record_id)),
         document_type when is_binary(document_type) <- Map.get(command, :document_type),
         document_id when is_binary(document_id) <- Map.get(command, :document_id),
         {:ok, one} <- Policy.decimal("1", 0) do
      {:ok,
       Policy.posting(%{
         ledger_id: "mes_core:batch",
         cause: cause,
         document_type: document_type,
         document_id: document_id,
         related_document_id: batch,
         legs: [Policy.leg(%{k: [batch, event], quantity: one, unit_ref: "event"})]
       })}
    else
      _ -> invalid()
    end
  end

  def declare(_command, _registration), do: invalid()

  defp invalid, do: {:error, {:invalid_posting, %{leg_no: 1}}}
end
