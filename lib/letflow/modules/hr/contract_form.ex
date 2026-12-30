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
  alias Letflow.Modules.Hr.DocumentSigner
  alias Letflow.Modules.Hr.LeaveMovements
  alias Letflow.Modules.Hr.Hiring
  alias Letflow.Modules.Hr.PrintValues
  alias Letflow.Modules.Hr.Registers
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @card "hr_employee_card"
  @contract "hr_contract"
  @register "hr_contract_register"
  @assignment "hr_assignment"

  @form_keys ~w(kind contract_date start_date end_date position_id unit_id work_place conclusion_place salary
                probation_months probation_from probation_to probation_reason signer_id)
  @terms ~w(position_id unit_id salary probation_months probation_from probation_to probation_reason work_place conclusion_place)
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
    case Ecto.UUID.cast(card_id) do
      {:ok, id} ->
        Cards.with_card_lock(prefix, id, fn -> save_locked(prefix, id, body, actor) end)

      :error ->
        {:error, :not_found}
    end
  end

  def save(_prefix, _card_id, _body, _actor), do: {:error, :not_found}

  # The card lock serialises two saves of one card (a double click, a retry); the contract row is
  # locked FOR UPDATE too, so a save cannot interleave with `Hiring.approve_contract/3`.
  defp save_locked(prefix, card_id, body, actor) do
    Repo.transaction(fn ->
      with {:ok, card} <- ReadApi.lookup(prefix, card_id, [@card]),
           :ok <- Cards.check_writable(card),
           {:ok, attrs} <- check_keys(body),
           {:ok, cid} <- Hiring.save_contract(prefix, card["record_id"], attrs, actor),
           :ok <- lock_contract(prefix, cid),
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

  defp lock_contract(prefix, record_id) do
    q =
      from(r in Latest, where: r.record_id == ^record_id, lock: "FOR UPDATE", select: r.record_id)

    if Repo.one(q, prefix: prefix), do: :ok, else: {:error, :not_found}
  end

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
    row = one(prefix, @register, "contract_id", contract["record_id"])

    new =
      contract
      |> register_values()
      |> put_liability(prefix, row)
      |> put_signer(prefix, contract, row)

    case row do
      nil ->
        # The paid annual leave is fixed when the row is posted, as the signer is (T-5358).
        new = Map.put(new, "annual_leave_days", LeaveMovements.annual_days(prefix))

        entry = %{
          entity_type: @register,
          field_values: new,
          actor_id: actor,
          idempotency_key: "hr-contract-register:" <> Ecto.UUID.generate()
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        with {:ok, %{record: record}} <- Records.create_record(entry, prefix, owner()) do
          {:ok, record.record_id, :created, Map.keys(new)}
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

  # The mark of a contract is fixed when its position is posted (T-5367): a row that already names
  # this position keeps what it holds (marked or not); a new position is read now.
  defp put_liability(values, prefix, row) do
    position = values["position_id"]

    marked? =
      case row do
        %{field_values: %{"position_id" => ^position} = old} -> old["materially_liable"] == true
        _ -> PrintValues.materially_liable?(prefix, position)
      end

    if marked?, do: Map.put(values, "materially_liable", true), else: values
  end

  # The signer of a posted contract and the printed values are fixed on the row (T-5366): a save
  # that keeps the chosen signer and the date keeps them. A stored "no signer" is read again, so a
  # signer added later reaches the print. A row posted before the signer was stored stays without
  # them (it prints by date) until a signer is chosen or the date changes.
  defp put_signer(values, prefix, contract, row) do
    old = if row, do: row.field_values, else: %{}
    signer_id = contract["signer_id"]

    same? =
      row && old["signer_id"] == signer_id && old["contract_date"] == values["contract_date"]

    values =
      if signer_id in [nil, ""], do: values, else: Map.put(values, "signer_id", signer_id)

    case same? && Map.fetch(old, "signer_snapshot") do
      {:ok, stored} when not is_map_key(stored, "none") ->
        Map.put(values, "signer_snapshot", stored)

      :error ->
        values

      _ ->
        company = DocumentSigner.company_of(prefix, [contract["employee_id"]])
        date = values["contract_date"]

        Map.put(
          values,
          "signer_snapshot",
          DocumentSigner.snapshot(prefix, company["record_id"], date, contract)
        )
    end
  end

  defp rewrite_register(prefix, row, new, actor) do
    old = row.field_values
    changed = changed_fields(old, new)

    if changed == [] do
      {:ok, row.record_id, :updated, []}
    else
      values =
        old
        |> Map.drop(@terms ++ ["end_date", "materially_liable", "signer_id", "signer_snapshot"])
        |> Map.merge(new)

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

    (@dates ++ @terms ++ ["materially_liable", "signer_id", "signer_snapshot", "source"])
    |> Enum.filter(&(norm(&1, Map.get(old, &1)) != norm(&1, Map.get(new, &1))))
    |> Enum.sort()
  end

  # Only an amount (salary) and a count of months compare as numbers; any other text compares as typed.
  @numeric ~w(salary probation_months)

  defp norm(_key, nil), do: nil
  defp norm(_key, ""), do: nil

  defp norm(key, v) when key in @numeric and (is_binary(v) or is_number(v)) do
    case v |> to_string() |> Decimal.parse() do
      {d, ""} -> Decimal.normalize(d)
      _ -> v
    end
  end

  defp norm(_key, v), do: v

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

  # The status and the end date of the probation follow the contract. A card that is already working
  # keeps its "passed" mark (who confirmed the probation and when): only a candidate becoming
  # `working` goes through the hiring's own status write.
  defp write_card(prefix, card, contract, actor) do
    probation_end = contract["probation_to"]

    cond do
      card["status"] == "candidate" ->
        with {:ok, _} <- Hiring.set_status(prefix, card, "working", probation_end, actor), do: :ok

      card["probation_end_date"] == probation_end ->
        :ok

      true ->
        fv = Map.drop(card, ~w(record_id entity_type probation_end_date))
        fv = if probation_end, do: Map.put(fv, "probation_end_date", probation_end), else: fv

        attrs = %{
          entity_type: @card,
          record_id: card["record_id"],
          field_values: fv,
          actor_id: actor,
          idempotency_key: Ecto.UUID.generate()
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        with {:ok, _} <- Records.update_record(attrs, prefix, owner()), do: :ok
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
      # T-5366: the creator of the contract (the default signer) and the values fixed on the row.
      "drafted_by" => contract && contract.field_values["drafted_by"],
      "signer_snapshot" => row && row.field_values["signer_snapshot"],
      "signer_name" => stored_signer_name(prefix, fields, row),
      "source" => row && row.field_values["source"],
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

  defp stored_signer_name(prefix, fields, row) do
    view = %{
      "signer_id" => fields["signer_id"],
      "signer_snapshot" => row && row.field_values["signer_snapshot"]
    }

    DocumentSigner.with_name(prefix, view)["signer_name"]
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
