defmodule Letflow.Modules.Hr.Hiring do
  @moduledoc """
  T-4435 (HR slice H3, build task B2; design `docs/bp/hr/h3-hiring.md` sections 3 and 4): the
  `hiring` order kind of the order engine.

  A hiring order names one `candidate` card and cites an APPROVED labour contract of that card
  (`body.contract_id`). The system copies position, unit, start date, salary and probation from
  the contract into the body when the draft is written (`expand/2`), so they are read-only on the
  order; a body key of the caller other than `contract_id` is refused.

  At approval (`post/3`, inside the approve transaction) the module re-checks the contract and the
  card, opens one row of the assignment register `hr_assignment` (`to_date` empty, the opening
  order cited) and sets the card status to `working` (and `probation_end_date`, T-4436). At cancel (`reverse/3`) it deletes that row
  and returns the card to `candidate` (BA decision for B2). A row already closed (`to_date` set,
  H4) cannot be reversed: `order_not_cancellable`.

  Refusals write nothing: `:contract_not_approved` (no contract, a foreign one, or one that is not
  approved), `:already_working` (an open assignment of the employee in the same position),
  `:employees_invalid` (the card is not a `candidate`). No masking or read log (D-277, postponed).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Entities.TypeExtensions
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.ContractRules
  alias Letflow.Modules.Hr.DocumentSigner
  alias Letflow.Modules.Hr.LeaveMovements
  alias Letflow.Modules.Hr.PrintValues
  alias Letflow.Modules.Hr.Registers
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @card "hr_employee_card"
  @contract "hr_contract"
  @assignment "hr_assignment"
  @contract_register "hr_contract_register"
  @contract_terms ~w(position_id unit_id salary probation_months probation_from probation_to probation_reason work_place)
  @copied ~w(position_id unit_id start_date salary probation_from probation_to)
  @contract_fields ~w(kind contract_date start_date end_date position_id unit_id work_place conclusion_place salary
                     probation_months probation_from probation_to probation_reason signer_id)

  @doc """
  Fills the body of a hiring draft from its contract. `fv` is the order's field values; the body
  may hold `contract_id` only. Returns `{:ok, fv}` with the copied fields, or the refusal.
  """
  @spec expand(String.t(), map()) :: {:ok, map()} | {:error, term()}
  def expand(prefix, %{"body" => %{"contract_id" => cid} = body, "employees" => [emp]} = fv)
      when is_binary(cid) and map_size(body) == 1 do
    with {:ok, contract} <- approved_contract(prefix, cid, emp) do
      copied = contract |> Map.take(@copied) |> Enum.reject(fn {_, v} -> is_nil(v) end)
      {:ok, Map.put(fv, "body", Map.merge(body, Map.new(copied)))}
    end
  end

  def expand(_prefix, _fv), do: {:error, {:field_invalid, "body"}}

  @doc """
  Writes the labour contract of a card (step 2 of the hiring; T-4440, design
  `docs/bp/hr/h3-hiring.md` sections 3 to 5): the record `hr_contract` of the card. The rules of the save
  are the pure module `Letflow.Modules.Hr.ContractRules` (build task B1): a fixed-term contract needs an
  end date, an open-ended one must not carry it, the salary is a positive amount, the probation dates are
  in order and a probation of "none" needs a typed reason. A field that is not filled is not written (the
  contract of an open-ended contract carries no end date).

  A second save of the same card REWRITES the contract of that card instead of writing a second one: the
  officer who retries after a refused step does not leave two contracts behind. The record is written under
  the hr Owner (the module owns the type).
  """
  @spec save_contract(String.t(), String.t(), map(), Ecto.UUID.t()) ::
          {:ok, String.t()} | {:error, term()}
  def save_contract(prefix, card_id, attrs, actor) when is_binary(prefix) and is_map(attrs) do
    with {:ok, card} <- ReadApi.lookup(prefix, card_id, [@card]),
         {:ok, attrs} <- contract_attrs(attrs),
         :ok <- DocumentSigner.check(prefix, attrs["signer_id"], [card_id]),
         {:ok, _warnings} <- ContractRules.check(attrs, nil),
         {:ok, values} <- contract_values(card, attrs),
         {:ok, id} <- write_contract(prefix, card["record_id"], values, actor) do
      {:ok, id}
    end
  end

  # The attributes of the contract as the rules and the record read them: the salary as an AMOUNT (a
  # canonical decimal string, so a client may send it as a number or as text) and every required field of
  # the type present (a missing one is a refusal of that field, never a broken write, INV-8).
  defp contract_attrs(attrs) do
    with :ok <- storable_text(attrs),
         {:ok, attrs} <- salary_amount(attrs),
         :ok <- required_fields(attrs) do
      {:ok, attrs}
    end
  end

  # A NUL byte cannot be stored in a record (INV-8): it is refused as a broken field.
  defp storable_text(attrs) do
    bad =
      Enum.find(@contract_fields, fn field ->
        value = Map.get(attrs, field)
        is_binary(value) and String.contains?(value, <<0>>)
      end)

    if bad, do: {:error, {:field_invalid, bad}}, else: :ok
  end

  # The salary: a number the client sent is read as an amount (the rules read a decimal string).
  defp salary_amount(attrs) do
    case Map.get(attrs, "salary") do
      value when is_float(value) ->
        {:ok, Map.put(attrs, "salary", Decimal.to_string(Decimal.from_float(value), :normal))}

      value when is_integer(value) ->
        {:ok, Map.put(attrs, "salary", Integer.to_string(value))}

      _ ->
        {:ok, attrs}
    end
  end

  # The fields the type `hr_contract` requires (priv/modules/hr/pack.json).
  defp required_fields(attrs) do
    Enum.reduce(~w(contract_date kind start_date position_id unit_id salary), :ok, fn field,
                                                                                      acc ->
      case acc do
        :ok ->
          if present?(Map.get(attrs, field)), do: :ok, else: {:error, {:field_invalid, field}}

        _ ->
          acc
      end
    end)
  end

  defp present?(nil), do: false
  defp present?(value) when is_binary(value), do: String.trim(value) != ""
  defp present?(_value), do: true

  # The values of the contract record: the fields the form filled, the card the contract belongs to and the
  # state the hiring process reads (an approved contract is the evidence of the step 2).
  defp contract_values(card, attrs) do
    values =
      Enum.reduce(
        @contract_fields,
        %{"employee_id" => card["record_id"], "state" => "approved"},
        fn field, acc ->
          case Map.get(attrs, field) do
            nil -> acc
            "" -> acc
            value -> Map.put(acc, field, value)
          end
        end
      )

    {:ok, Map.update(values, "salary", nil, &amount_number/1)}
  end

  # The salary as the number the record stores (the field of the type is a loose decimal: the schema of a
  # record wants a number).
  defp amount_number(nil), do: nil

  defp amount_number(value) when is_binary(value) do
    case Float.parse(value) do
      {amount, ""} -> if amount == Float.round(amount), do: trunc(amount), else: amount
      _ -> value
    end
  end

  defp amount_number(value), do: value

  # The contract of a card (the newest one written): a second save rewrites it.
  defp contract_of(prefix, card_id) when is_binary(card_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == @contract and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^card_id),
        order_by: [desc: r.inserted_at, desc: r.record_id],
        limit: 1
      )

    Repo.one(q, prefix: prefix)
  end

  defp contract_of(_prefix, _card_id), do: nil

  # A value the schema of the record refuses (a number where the type wants text) is a refusal of
  # the body, not a fault of the server (INV-8). Nothing is written by a refused record write.
  defp write_contract(prefix, card_id, values, actor) do
    case store_contract(prefix, card_id, values, actor) do
      {:error, {:record_payload_invalid, _violations}} -> {:error, {:field_invalid, "body"}}
      {:error, {:record_size_exceeded, _what}} -> {:error, {:field_invalid, "body"}}
      {:error, :record_not_encodable} -> {:error, {:field_invalid, "body"}}
      other -> other
    end
  end

  defp store_contract(prefix, card_id, values, actor) do
    case contract_of(prefix, card_id) do
      nil ->
        entry = %{
          entity_type: @contract,
          # The person who creates the contract: the default signer when they may sign (T-5366).
          field_values: Map.put(values, "drafted_by", actor),
          actor_id: actor,
          idempotency_key: "hr-contract:" <> Ecto.UUID.generate()
        }

        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        with {:ok, %{record: record}} <- Records.create_record(entry, prefix, owner()),
             do: {:ok, record.record_id}

      row ->
        values = Map.merge(Map.take(row.field_values, ["drafted_by"]), values)

        if same_contract?(row.field_values, values) do
          {:ok, row.record_id}
        else
          attrs = %{
            entity_type: @contract,
            record_id: row.record_id,
            field_values: values,
            actor_id: actor,
            idempotency_key: "hr-contract:" <> Ecto.UUID.generate()
          }

          # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
          with {:ok, %{record: record}} <- Records.update_record(attrs, prefix, owner()),
               do: {:ok, record.record_id}
        end
    end
  end

  # A save of the same data writes nothing (no second event of the record): the stored document and the
  # new values hold the same non-empty keys with the same values (an amount compares as a number).
  # REQ-550 slice I3 (design `docs/design/x-values-on-module-managed-types.md` section 5.2): the
  # comparison is of two WHOLE documents, so the tenant's `x_` keys are dropped from both sides: a
  # tenant value on the record must not make the module believe the contract changed.
  defp same_contract?(stored, values) do
    stored = TypeExtensions.drop_extension_values(stored)
    values = TypeExtensions.drop_extension_values(values)
    keys = Enum.uniq(Map.keys(stored) ++ Map.keys(values))

    Enum.all?(keys, fn key ->
      norm_value(key, Map.get(stored, key)) == norm_value(key, Map.get(values, key))
    end)
  end

  # Only the amount and the count of months compare as numbers; any other text compares as typed.
  defp norm_value(key, v)
       when key in ~w(salary probation_months) and (is_number(v) or is_binary(v)) do
    case v |> to_string() |> Decimal.parse() do
      {d, ""} -> Decimal.normalize(d)
      _ -> v
    end
  end

  defp norm_value(_key, v), do: v

  @doc """
  Approves the labour contract `id` and posts it to the contract register (T-4836, the gap analysis
  P-12, BP-HR-32 and BP-HR-34; design `docs/bp/hr/h3-hiring.md` sections 4 and 7).

  In one transaction, under a row lock of the contract: one row of `hr_contract_register` is written
  (the contract, its date, the employee, the kind, the dates of the work, the state `valid`); the
  insert of that row allocates the number of the contract (series `hr.contract`, period none, bound
  at install); the contract is set to `approved`. This also covers a contract that the form stored
  as `approved` before the posting existed (it has no register row yet). Returns a summary of the contract with
  its `number` (a summary: the identity, dates, state and register row, not every field).

  Refusals write nothing: `:not_found` (an id that is not a contract of this tenant, INV-5),
  `:contract_already_approved` (a register row exists: a second approve never takes a second number).
  """
  @spec approve_contract(String.t(), term(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def approve_contract(prefix, id, actor) when is_binary(prefix) and is_binary(actor) do
    Repo.transaction(fn ->
      with {:ok, %{"record_id" => cid}} <- ReadApi.lookup(prefix, id, [@contract]),
           :ok <- lock_contract(prefix, cid),
           {:ok, contract} <- ReadApi.lookup(prefix, cid, [@contract]),
           nil <- register_row(prefix, cid),
           {:ok, row_id} <- post_contract(prefix, contract, actor),
           {:ok, _} <- set_contract_state(prefix, contract, "approved", actor) do
        contract
        |> Map.take([
          "record_id",
          "employee_id",
          "contract_date",
          "kind",
          "start_date",
          "end_date"
        ])
        |> Map.merge(%{"state" => "approved", "register_row_id" => row_id})
        |> Map.put("number", Registers.contract_number(prefix, row_id))
      else
        %{} -> Repo.rollback(:contract_already_approved)
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  def approve_contract(_prefix, _id, _actor), do: {:error, :not_found}

  defp lock_contract(prefix, record_id) do
    q =
      from(r in Latest, where: r.record_id == ^record_id, lock: "FOR UPDATE", select: r.record_id)

    if Repo.one(q, prefix: prefix), do: :ok, else: {:error, :not_found}
  end

  defp register_row(prefix, contract_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == @contract_register and not r.deleted and
            fragment("?->>'contract_id' = ?", r.field_values, ^contract_id),
        limit: 1
      )

    Repo.one(q, prefix: prefix)
  end

  # The creation of the row allocates the number (the type is bound to the series at install).
  defp post_contract(prefix, contract, actor) do
    values =
      contract
      |> Map.take(["employee_id", "contract_date", "kind", "start_date", "end_date"])
      |> Map.merge(
        contract
        |> Map.take(@contract_terms)
        |> Map.reject(fn {_, v} -> is_nil(v) end)
      )
      |> Map.put("contract_id", contract["record_id"])
      |> Map.put("state", "valid")
      |> Map.put("source", "hiring")
      |> put_liability(prefix)
      |> Map.merge(signer_values(prefix, contract))
      # The paid annual leave is fixed at approval, as the signer is (T-5358).
      |> Map.put("annual_leave_days", LeaveMovements.annual_days(prefix))

    entry = %{
      entity_type: @contract_register,
      field_values: values,
      actor_id: actor,
      idempotency_key: "hr-contract-register:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    with {:ok, %{record: record}} <- Records.create_record(entry, prefix, owner()),
         do: {:ok, record.record_id}
  end

  # The approval of the contract fixes its signer and the printed values (T-5366).
  defp signer_values(prefix, contract) do
    company = DocumentSigner.company_of(prefix, [contract["employee_id"]])

    snapshot =
      DocumentSigner.snapshot(prefix, company["record_id"], contract["contract_date"], contract)

    %{"signer_snapshot" => snapshot}
  end

  # The mark of the position is copied onto the register row at approval (T-5367), so a later
  # change of the position does not rewrite a signed contract.
  defp put_liability(values, prefix) do
    if PrintValues.materially_liable?(prefix, values["position_id"]),
      do: Map.put(values, "materially_liable", true),
      else: values
  end

  defp set_contract_state(prefix, contract, state, actor) do
    values = contract |> Map.drop(["record_id", "entity_type"]) |> Map.put("state", state)

    attrs = %{
      entity_type: @contract,
      record_id: contract["record_id"],
      field_values: values,
      actor_id: actor,
      idempotency_key: "hr-contract:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.update_record(attrs, prefix, owner())
  end

  @doc "The posting at approval: opens the assignment row and sets the card `working`."
  @spec post(map(), map()) :: :ok | {:error, term()}
  def post(%{"employees" => [emp], "body" => body} = order, %{prefix: prefix, actor_id: actor}) do
    with {:ok, _} <- approved_contract(prefix, body["contract_id"], emp),
         {:ok, card} <- ReadApi.lookup(prefix, emp, [@card]),
         :ok <- check_not_working(prefix, emp, body["position_id"]),
         :ok <- check_candidate(card),
         {:ok, _} <- open_row(prefix, order, emp, actor),
         {:ok, _} <- set_status(prefix, card, "working", body["probation_to"], actor) do
      :ok
    end
  end

  def post(_order, _ctx), do: {:error, :employees_invalid}

  @doc "The reversal at cancel: deletes the open assignment row, the card is a `candidate` again."
  @spec reverse(map(), map()) :: :ok | {:error, term()}
  def reverse(%{"employees" => [emp], "record_id" => order_id}, %{prefix: prefix, actor_id: actor}) do
    with {:ok, row} <- opened_row(prefix, order_id),
         :ok <- check_open(row),
         {:ok, _} <- delete_row(prefix, row.record_id, actor),
         {:ok, card} <- ReadApi.lookup(prefix, emp, [@card]),
         {:ok, _} <- set_status(prefix, card, "candidate", nil, actor) do
      :ok
    else
      _ -> {:error, :order_not_cancellable}
    end
  end

  def reverse(_order, _ctx), do: {:error, :order_not_cancellable}

  # --- reads ----------------------------------------------------------------------------------

  defp approved_contract(prefix, cid, emp) when is_binary(cid) do
    case ReadApi.lookup(prefix, cid, [@contract]) do
      {:ok, %{"state" => "approved", "employee_id" => ^emp} = contract} -> {:ok, contract}
      _ -> {:error, :contract_not_approved}
    end
  end

  defp approved_contract(_prefix, _cid, _emp), do: {:error, :contract_not_approved}

  defp check_candidate(%{"status" => "candidate"}), do: :ok
  defp check_candidate(_), do: {:error, :employees_invalid}

  defp check_not_working(prefix, emp, position) do
    q =
      from(r in Latest,
        where:
          r.entity_type == @assignment and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^emp) and
            fragment("?->>'position_id' = ?", r.field_values, ^position) and
            fragment("?->>'to_date' is null", r.field_values)
      )

    if Letflow.Repo.exists?(q, prefix: prefix), do: {:error, :already_working}, else: :ok
  end

  defp opened_row(prefix, order_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == @assignment and not r.deleted and
            fragment("?->>'opening_order_id' = ?", r.field_values, ^order_id),
        limit: 1
      )

    case Letflow.Repo.one(q, prefix: prefix) do
      nil -> {:error, :not_found}
      row -> {:ok, row}
    end
  end

  defp check_open(%{field_values: %{"to_date" => nil}}), do: :ok
  defp check_open(%{field_values: fv}) when not is_map_key(fv, "to_date"), do: :ok
  defp check_open(_), do: {:error, :closed}

  # --- writes (own-record system path under the module authority) ------------------------------

  defp open_row(prefix, order, emp, actor) do
    body = order["body"]

    fv = %{
      "employee_id" => emp,
      "unit_id" => body["unit_id"],
      "position_id" => body["position_id"],
      "from_date" => body["start_date"],
      "opening_order_id" => order["record_id"]
    }

    attrs = %{
      entity_type: @assignment,
      field_values: fv,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.create_record(attrs, prefix, owner())
  end

  defp delete_row(prefix, id, actor) do
    attrs = %{
      entity_type: @assignment,
      record_id: id,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.delete_record(attrs, prefix, owner())
  end

  # The probation of the card follows the order: its end date is copied at approval, and both the
  # date and the "passed" mark go when the order is cancelled.
  @doc false
  # Public for `Letflow.Modules.Hr.ContractForm` (REQ-941 part 2): the card form moves the card the
  # same way the approval of a hiring order does.
  @spec set_status(String.t(), map(), String.t(), String.t() | nil, Ecto.UUID.t()) ::
          {:ok, term()} | {:error, term()}
  def set_status(prefix, card, status, probation_end, actor) do
    fv =
      card
      |> Map.drop(
        ~w(record_id entity_type probation_end_date probation_passed_date probation_passed_by)
      )
      |> Map.put("status", status)
      |> then(&if(probation_end, do: Map.put(&1, "probation_end_date", probation_end), else: &1))

    attrs = %{
      entity_type: @card,
      record_id: card["record_id"],
      field_values: fv,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.update_record(attrs, prefix, owner())
  end

  defp owner, do: ManagedTypes.owner_for!(Hr)
end
