defmodule Letflow.Modules.Hr.ContractForm do
  @moduledoc """
  REQ-941 part 2 (SR-21, BP-HR-32, BP-HR-34): the contract form of the employee card,
  `GET` and `POST /employees/:id/contracts`.

  `save/4` writes, in ONE transaction and in this order: the contract document (through
  `Letflow.Modules.Hr.Hiring.save_contract/4`, which applies `ContractRules`), the labour contract
  register row (create with source `card`, rewrite of a row of source `card`, or completion of a row
  posted before the terms existed; a row of source `hiring` that already has terms is
  `:contract_already_posted`), the assignment register row (open one, or rewrite an open one that names
  no order; an open row that names an order is left alone), the card (`candidate` becomes `working`,
  `probation_end_date` follows the contract) and exactly ONE audit line (names of the fields, never
  values). A re-save with the same data writes no audit line and no register event.

  The keys of the body are checked FIRST against the closed list of the form: any other key
  (`employee_id`, `state`, `number`, `contract_id`, `register_row_id`, `source`, `row_id`, ...) is
  `{:field_not_allowed, key}` and nothing is written (D-170). `get/2` writes nothing.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Modules.Hr.Hiring
  alias Letflow.Modules.Hr.Registers
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @card "hr_employee_card"
  @contract "hr_contract"
  @register "hr_contract_register"
  @assignment "hr_assignment"

  @form_keys ~w(kind contract_date start_date end_date position_id unit_id work_place salary
                probation_months probation_from probation_to probation_reason)
  @terms ~w(position_id unit_id salary probation_months probation_from probation_to probation_reason work_place)
  @dates ~w(kind contract_date start_date end_date)

  @doc "The contract of the card `card_id`, its register number and its assignment row. Writes nothing."
  @spec get(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def get(prefix, card_id) when is_binary(prefix) do
    with {:ok, card} <- ReadApi.lookup(prefix, card_id, [@card]) do
      emp = card["record_id"]
      contract = one(prefix, @contract, "employee_id", emp)
      row = contract && one(prefix, @register, "contract_id", contract.record_id)
      {:ok, view(prefix, emp, contract, row, open_assignment(prefix, emp))}
    end
  end

  def get(_prefix, _card_id), do: {:error, :not_found}

  @doc """
  Saves the contract form of the card. `{:ok, summary, :created | :updated}`: `:created` when the
  register row is new (201), `:updated` otherwise (200).
  """
  @spec save(String.t(), term(), term(), Ecto.UUID.t()) ::
          {:ok, map(), :created | :updated} | {:error, term()}
  def save(prefix, card_id, body, actor) when is_binary(prefix) do
    Repo.transaction(fn ->
      with {:ok, card} <- ReadApi.lookup(prefix, card_id, [@card]),
           :ok <- Cards.check_writable(card),
           {:ok, attrs} <- check_keys(body),
           {:ok, cid} <- Hiring.save_contract(prefix, card["record_id"], attrs, actor),
           {:ok, contract} <- ReadApi.lookup(prefix, cid, [@contract]),
           {:ok, row_id, outcome, changed} <- write_register(prefix, contract, actor),
           {:ok, assign_id} <- write_assignment(prefix, card["record_id"], contract, actor),
           :ok <- write_card(prefix, card, contract, actor),
           :ok <- audit(prefix, actor, row_id, outcome, changed) do
        emp = card["record_id"]
        row = one(prefix, @register, "contract_id", cid)

        summary =
          view(
            prefix,
            emp,
            one(prefix, @contract, "employee_id", emp),
            row,
            open_assignment(prefix, emp)
          )

        {Map.put(summary, "assignment_row_id", assign_id), outcome}
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
    |> case do
      {:ok, {summary, outcome}} -> {:ok, summary, outcome}
      {:error, reason} -> {:error, reason}
    end
  end

  def save(_prefix, _card_id, _body, _actor), do: {:error, :not_found}

  # -- the body ---------------------------------------------------------------------------------

  defp check_keys(body) when is_map(body) do
    case Enum.find(Map.keys(body), &(&1 not in @form_keys)) do
      nil -> {:ok, body}
      key -> {:error, {:field_not_allowed, key}}
    end
  end

  defp check_keys(_body), do: {:error, {:field_invalid, "body"}}

  # -- the contract register row ----------------------------------------------------------------

  defp write_register(prefix, contract, actor) do
    new = register_values(contract)

    case one(prefix, @register, "contract_id", contract["record_id"]) do
      nil ->
        entry = %{
          entity_type: @register,
          field_values: new,
          actor_id: actor,
          idempotency_key: "hr-contract-register:" <> Ecto.UUID.generate()
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        with {:ok, %{record: record}} <- Records.create_record(entry, prefix, owner()) do
          {:ok, record.record_id, :created, ["created"]}
        end

      %{field_values: %{"source" => "hiring"} = old} = row ->
        if terms?(old) do
          {:error, :contract_already_posted}
        else
          rewrite_register(prefix, row, new, actor)
        end

      row ->
        rewrite_register(prefix, row, new, actor)
    end
  end

  defp rewrite_register(prefix, row, new, actor) do
    old = row.field_values
    changed = changed_fields(old, new)

    if changed == [] do
      {:ok, row.record_id, :updated, []}
    else
      values = old |> Map.drop(@terms ++ ["end_date"]) |> Map.merge(new)

      attrs = %{
        entity_type: @register,
        record_id: row.record_id,
        field_values: values,
        actor_id: actor,
        idempotency_key: "hr-contract-register:" <> Ecto.UUID.generate()
      }

      # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
      with {:ok, _} <- Records.update_record(attrs, prefix, owner()) do
        {:ok, row.record_id, :updated, changed}
      end
    end
  end

  defp register_values(contract) do
    contract
    |> Map.take(@dates ++ @terms ++ ["employee_id"])
    |> Map.reject(fn {_k, v} -> is_nil(v) or v == "" end)
    |> Map.put("contract_id", contract["record_id"])
    |> Map.put("state", "valid")
    |> Map.put("source", "card")
  end

  defp terms?(values), do: Enum.any?(@terms, &(not is_nil(Map.get(values, &1))))

  # The names of the fields whose value differs between the stored row and the new values.
  defp changed_fields(old, new) do
    old = if Map.get(old, "source") == "card", do: old, else: Map.put(old, "source", "card")

    (@dates ++ @terms ++ ["source"])
    |> Enum.filter(&(norm(Map.get(old, &1)) != norm(Map.get(new, &1))))
    |> Enum.sort()
  end

  defp norm(nil), do: nil
  defp norm(""), do: nil
  defp norm(v) when is_number(v), do: v |> to_string() |> Decimal.new() |> Decimal.normalize()

  defp norm(v) when is_binary(v) do
    case Decimal.parse(v) do
      {d, ""} -> Decimal.normalize(d)
      _ -> v
    end
  end

  defp norm(v), do: v

  # -- the assignment row -----------------------------------------------------------------------

  defp write_assignment(prefix, emp, contract, actor) do
    values = %{
      "unit_id" => contract["unit_id"],
      "position_id" => contract["position_id"],
      "from_date" => contract["start_date"]
    }

    case open_assignment(prefix, emp) do
      nil ->
        entry = %{
          entity_type: @assignment,
          field_values: Map.put(values, "employee_id", emp),
          actor_id: actor,
          idempotency_key: Ecto.UUID.generate()
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        with {:ok, %{record: record}} <- Records.create_record(entry, prefix, owner()),
             do: {:ok, record.record_id}

      %{field_values: %{"opening_order_id" => order}} = row when is_binary(order) ->
        {:ok, row.record_id}

      row ->
        if Enum.all?(values, fn {k, v} -> Map.get(row.field_values, k) == v end) do
          {:ok, row.record_id}
        else
          attrs = %{
            entity_type: @assignment,
            record_id: row.record_id,
            field_values: Map.merge(row.field_values, values),
            actor_id: actor,
            idempotency_key: Ecto.UUID.generate()
          }

          # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
          with {:ok, _} <- Records.update_record(attrs, prefix, owner()),
               do: {:ok, row.record_id}
        end
    end
  end

  # The open assignment row of the employee (no `to_date`), the newest first.
  defp open_assignment(prefix, emp) do
    q =
      from(r in Latest,
        where:
          r.entity_type == @assignment and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^emp) and
            fragment("?->>'to_date' is null", r.field_values),
        order_by: [desc: r.inserted_at, desc: r.record_id],
        limit: 1
      )

    Repo.one(q, prefix: prefix)
  end

  # -- the card ---------------------------------------------------------------------------------

  defp write_card(prefix, card, contract, actor) do
    status = if card["status"] == "candidate", do: "working", else: card["status"]
    probation_end = contract["probation_to"]

    if status == card["status"] and card["probation_end_date"] == probation_end do
      :ok
    else
      with {:ok, _} <- Hiring.set_status(prefix, card, status, probation_end, actor), do: :ok
    end
  end

  # -- the audit line ---------------------------------------------------------------------------

  defp audit(_prefix, _actor, _row_id, :updated, []), do: :ok

  defp audit(prefix, actor, row_id, outcome, changed) do
    action =
      if outcome == :created,
        do: "hr_contract_register.created",
        else: "hr_contract_register.updated"

    entry = %{
      actor_id: actor,
      action: action,
      resource_type: @register,
      resource_id: row_id,
      before_state: nil,
      after_state: %{"fields" => Enum.sort(changed)}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # -- reads ------------------------------------------------------------------------------------

  defp view(prefix, emp, contract, row, assign) do
    {fields, cid} =
      case contract do
        nil -> {%{}, nil}
        %{field_values: fv} = c -> {Map.take(fv, @form_keys ++ ["state"]), c.record_id}
      end

    %{
      "employee_id" => emp,
      "contract" => fields,
      "contract_id" => cid,
      "number" => row && Registers.contract_number(prefix, row.record_id),
      "state" => row && row.field_values["state"],
      "register_row_id" => row && row.record_id,
      "assignment" =>
        assign &&
          %{
            "record_id" => assign.record_id,
            "unit_id" => assign.field_values["unit_id"],
            "position_id" => assign.field_values["position_id"],
            "from_date" => assign.field_values["from_date"]
          }
    }
  end

  defp one(prefix, type, field, value) do
    q =
      from(r in Latest,
        where:
          r.entity_type == ^type and not r.deleted and
            fragment("?->>? = ?", r.field_values, ^field, ^value),
        order_by: [desc: r.inserted_at, desc: r.record_id],
        limit: 1
      )

    Repo.one(q, prefix: prefix)
  end

  defp owner, do: ManagedTypes.owner_for!(Hr)
end
