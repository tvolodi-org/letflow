defmodule Letflow.Modules.Hr.DismissalDocuments do
  @moduledoc """
  T-4451 (HR slice H4, build task H4-1; design `docs/bp/hr/h4-dismissal.md` section 1, step 1): the
  basis documents of a dismissal, one managed type `hr_dismissal_document` with two kinds: the
  employee's `application` and the employer's `notice` of a negative probation result.

  A draft is created for a `working` card (R1), not while a dismissal order of the employee is open
  (R4), and a notice only while the probation runs unmarked (R2). "Execute and approve" writes the
  two facts `executed` and `approved` as two record versions; a notice then gets its own number
  (D3: series `hr.notice`, per year) on a row of `hr_notice_register`, allocated in the same
  transaction, so a refusal uses no number. An application has no number.

  A draft can be deleted (the delete event stays in the record history). An approved document can
  be cancelled while no dismissal order of the employee is open; the number of a notice is then
  returned if it is the last one, else logged as a gap (`NumberSequences.cancel_number/4`).

  The postal address and e-mail live on the notice, not on the card (D6). No masking or read log
  (D-277, postponed). `prefix` is the tenant of the request (INV-1).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Modules.Hr.Dismissal
  alias Letflow.Modules.Hr.DocumentSigner
  alias Letflow.Modules.ReadApi
  alias Letflow.NumberSequences
  alias Letflow.Repo

  @type_name "hr_dismissal_document"
  @register "hr_notice_register"
  @common ~w(kind employee_id document_date place free_text)
  @notice_only ~w(title legal_basis grounds postal_address personal_email signer_id)
  @text_max 500
  @max_grounds 20

  @doc """
  Creates a draft. `attrs` (string keys): `kind`, `employee_id`, `document_date` required; `place`,
  `free_text` optional; a notice needs `grounds` (1 to #{@max_grounds} lines) and may carry `title`,
  `legal_basis`, `postal_address`, `personal_email`. Position and unit are copied from the open
  assignment.
  """
  @spec create(String.t(), term(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def create(prefix, %{} = attrs, actor) when is_binary(prefix) and is_binary(actor) do
    with :ok <- validate(attrs),
         {:ok, %{"record_id" => emp} = card} <-
           Dismissal.working_card(prefix, attrs["employee_id"]),
         :ok <- DocumentSigner.check(prefix, attrs["signer_id"], [emp]) do
      Cards.with_card_lock(prefix, emp, fn ->
        with :ok <- check_open(prefix, attrs["kind"], card) do
          assigned =
            Map.take(Dismissal.assignment(prefix, emp) || %{}, ["position_id", "unit_id"])

          fv =
            attrs
            |> Map.reject(fn {key, value} -> key == "signer_id" and value in [nil, ""] end)
            |> Map.merge(assigned)
            |> Map.merge(%{"employee_id" => emp, "state" => "draft", "drafted_by" => actor})

          with {:ok, id} <- put(prefix, :create, @type_name, nil, fv, actor), do: get(prefix, id)
        end
      end)
    end
  end

  def create(_prefix, _attrs, _actor), do: {:error, {:field_invalid, "body"}}

  @doc """
  The document `id` of this tenant, a notice with its `number` once approved; any other id is
  `{:error, :not_found}` (INV-5).
  """
  @spec get(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def get(prefix, id) do
    with {:ok, doc} <- ReadApi.lookup(prefix, id, [@type_name]) do
      case doc["register_row_id"] do
        nil ->
          {:ok, doc}

        row ->
          case NumberSequences.number_for(@register, row, prefix) do
            # The number of a cancelled notice went back to the series.
            nil -> {:ok, doc}
            number -> {:ok, Map.put(doc, "number", number)}
          end
      end
    end
  end

  @doc """
  Execute and approve in one action. Refusals: `:not_found`, `:document_not_draft`,
  `:order_date_outside_period` (a notice dated outside the year of its series) and the rules of
  `create/3` again, because the card may have changed since the draft.
  """
  @spec approve(String.t(), term(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def approve(prefix, id, actor) when is_binary(prefix) and is_binary(actor) do
    Repo.transaction(fn ->
      with {:ok, %{"record_id" => doc_id}} <- get(prefix, id),
           :ok <- lock(prefix, doc_id),
           {:ok, doc} <- get(prefix, doc_id),
           :ok <- check_draft(doc),
           {:ok, card} <- Dismissal.working_card(prefix, doc["employee_id"]),
           :ok <- check_open(prefix, doc["kind"], card),
           {:ok, register} <- number_notice(prefix, doc, actor),
           fv = Map.drop(doc, ["record_id", "entity_type"]),
           executed = Map.put(fv, "state", "executed"),
           {:ok, _} <- put(prefix, :update, @type_name, doc_id, executed, actor),
           approved =
             fv
             |> Map.merge(Map.put(register, "state", "approved"))
             |> Map.merge(signer_snapshot(prefix, doc)),
           {:ok, _} <- put(prefix, :update, @type_name, doc_id, approved, actor),
           {:ok, doc} <- get(prefix, doc_id) do
        doc
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc "Deletes a draft. Refusals: `:not_found`, `:document_not_draft`."
  @spec delete(String.t(), term(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def delete(prefix, id, actor) when is_binary(prefix) and is_binary(actor) do
    Repo.transaction(fn ->
      with {:ok, %{"record_id" => doc_id}} <- get(prefix, id),
           :ok <- lock(prefix, doc_id),
           {:ok, doc} <- get(prefix, doc_id),
           :ok <- check_draft(doc),
           {:ok, _} <- remove(prefix, doc_id, actor) do
        doc
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  @doc """
  Cancels an approved document; it stays readable. Refusals: `:not_found`,
  `:document_not_approved`, `:dismissal_open` (a dismissal order of the employee may rest on it;
  delete the draft order first). Runs under the card's lock, like the order writers.
  """
  @spec cancel(String.t(), term(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def cancel(prefix, id, actor) when is_binary(prefix) and is_binary(actor) do
    with {:ok, %{"record_id" => doc_id, "employee_id" => emp}} <- get(prefix, id) do
      Cards.with_card_lock(prefix, emp, fn ->
        Repo.transaction(fn ->
          with :ok <- lock(prefix, doc_id),
               {:ok, doc} <- get(prefix, doc_id),
               :ok <- check_approved(doc),
               :ok <- Dismissal.check_no_open(prefix, emp, nil),
               :ok <- cancel_number(prefix, doc, actor),
               fv = Map.drop(doc, ["record_id", "entity_type", "number"]),
               cancelled = Map.put(fv, "state", "cancelled"),
               {:ok, _} <- put(prefix, :update, @type_name, doc_id, cancelled, actor),
               {:ok, doc} <- get(prefix, doc_id) do
            doc
          else
            {:error, reason} -> Repo.rollback(reason)
          end
        end)
      end)
    end
  end

  # The approval of a notice fixes its signer and the printed values (T-5366); an application is
  # signed by the employee.
  defp signer_snapshot(prefix, %{"kind" => "notice"} = doc) do
    company = DocumentSigner.company_of(prefix, [doc["employee_id"]])

    %{
      "signer_snapshot" =>
        DocumentSigner.snapshot(prefix, company["record_id"], doc["document_date"], doc)
    }
  end

  defp signer_snapshot(_prefix, _doc), do: %{}

  # --- rules ----------------------------------------------------------------------------------

  defp check_open(prefix, kind, %{"record_id" => emp} = card) do
    type = if kind == "notice", do: "probation_failed", else: "agreement"

    with :ok <- Dismissal.check_probation(type, card, nil),
         do: Dismissal.check_no_open(prefix, emp, nil)
  end

  defp check_draft(%{"state" => "draft"}), do: :ok
  defp check_draft(_), do: {:error, :document_not_draft}

  defp check_approved(%{"state" => "approved"}), do: :ok
  defp check_approved(_), do: {:error, :document_not_approved}

  # Byte bounds come before any other work on a text (INV-8).
  defp validate(%{"kind" => kind} = attrs) when kind in ["application", "notice"] do
    allowed = if kind == "notice", do: @common ++ @notice_only, else: @common

    cond do
      key = Enum.find(Map.keys(attrs), &(&1 not in allowed)) ->
        {:error, {:field_not_allowed, to_string(key)}}

      key =
          Enum.find(allowed -- ~w(kind employee_id document_date grounds), &bad_text?(attrs[&1])) ->
        {:error, {:field_invalid, key}}

      not date?(attrs["document_date"]) ->
        {:error, {:field_invalid, "document_date"}}

      kind == "notice" and not grounds?(attrs["grounds"]) ->
        {:error, {:field_invalid, "grounds"}}

      true ->
        :ok
    end
  end

  defp validate(_), do: {:error, {:field_invalid, "kind"}}

  defp bad_text?(nil), do: false

  defp bad_text?(v),
    do: not (is_binary(v) and byte_size(v) <= @text_max and not String.contains?(v, <<0>>))

  defp date?(v),
    do: is_binary(v) and byte_size(v) <= 10 and match?({:ok, _}, Date.from_iso8601(v))

  defp grounds?(lines) when is_list(lines) and lines != [] do
    length(lines) <= @max_grounds and
      Enum.all?(lines, &(is_binary(&1) and not bad_text?(&1) and String.trim(&1) != ""))
  end

  defp grounds?(_), do: false

  # --- writes ---------------------------------------------------------------------------------

  defp number_notice(prefix, %{"kind" => "notice"} = doc, actor) do
    with :ok <- check_period(prefix, doc["document_date"]) do
      fv = %{
        "document_id" => doc["record_id"],
        "employee_id" => doc["employee_id"],
        "notice_date" => doc["document_date"],
        "approved_by" => actor,
        "approved_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      }

      with {:ok, row} <- put(prefix, :create, @register, nil, fv, actor),
           do: {:ok, %{"register_row_id" => row}}
    end
  end

  defp number_notice(_prefix, _doc, _actor), do: {:ok, %{}}

  defp cancel_number(prefix, %{"register_row_id" => row}, actor) when is_binary(row) do
    with {:ok, _} <- NumberSequences.cancel_number(@register, row, actor, prefix), do: :ok
  end

  defp cancel_number(_prefix, _doc, _actor), do: :ok

  defp check_period(prefix, date) do
    case NumberSequences.fetch_binding(@register, prefix) do
      {:ok, %{period: "year"} = definition} ->
        if String.slice(date, 0, 4) == NumberSequences.current_period(definition),
          do: :ok,
          else: {:error, :order_date_outside_period}

      _ ->
        :ok
    end
  end

  defp lock(prefix, record_id) do
    q =
      from(r in Latest, where: r.record_id == ^record_id, lock: "FOR UPDATE", select: r.record_id)

    if Repo.one(q, prefix: prefix), do: :ok, else: {:error, :not_found}
  end

  defp remove(prefix, id, actor) do
    attrs = %{
      entity_type: @type_name,
      record_id: id,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.delete_record(attrs, prefix, ManagedTypes.owner_for!(Hr))
  end

  # The own-record system path under the module authority; answers the record id.
  defp put(prefix, op, entity_type, id, fv, actor) do
    attrs = %{
      entity_type: entity_type,
      field_values: fv,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    owner = ManagedTypes.owner_for!(Hr)

    result =
      case op do
        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        :create -> Records.create_record(attrs, prefix, owner)
        # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
        :update -> Records.update_record(Map.put(attrs, :record_id, id), prefix, owner)
      end

    case result do
      {:ok, %{record: record}} -> {:ok, record.record_id}
      {:ok, _} -> {:ok, id}
      {:error, _} = err -> err
    end
  end
end
