defmodule Letflow.Modules.Hr.Cards do
  @moduledoc """
  T-4406 (HR slice H1, build task B3; design `docs/bp/hr/h1-module-shell.md` sections 4.1, 4.2 and
  7; owner decisions D-276 and D-277): the employee card, create, list and read.

  `create/3` writes the org employee (through `Letflow.Modules.Org.create_employee/3`, so every
  org rule applies: live unit, position of that unit, user of the tenant, unique code) and the HR
  card (`hr_employee_card`, `org_employee_id` the new employee's record id) in ONE transaction: a
  refusal of either writes nothing. The personnel number is the org employee's `code`; its
  `full_name` is "Surname Name Patronymic" (A-30). One audit line `hr_employee_card.created` is
  appended in the same transaction; it carries the NAMES of the written fields, never values
  (design 4.3). No masking, encryption, reveal action or read log (D-277, postponed).

  Rules, each a refusal that writes nothing (`{:error, {:field_invalid, key}}` or
  `{:field_not_allowed, key}`): surname, name, gender and status are required; gender is `female`
  or `male`; status is `candidate`, `working` or `dismissed`; the IIN is exactly 12 ASCII digits
  when given (UAT assumption, to be confirmed by the process owner); the birth date is not in the
  future and the identity issue date is not before it; a text is at most 1000 bytes (checked
  before any per-character work). The same surname, name and patronymic as another card is a
  WARNING (`"same_full_name"` in `"warnings"`), not a refusal (A-31).

  The tenant is the `prefix` only (INV-1); the actor comes from the server-resolved principal.
  `list/2` filters by exact `surname`, `iin` or `code` (personnel number) and pages by record id.
  The read of the employee picker (QA report SR-15) needs the surname as a PREFIX, so `list/2`
  reads `surname_prefix` too: the start of the surname, never the whole of it (the list page keeps
  the exact `surname`). The filter is a read of the same route, with the same permission and the
  same tenant scope: it shows no card of another tenant and no card the exact filter hides.
  The request carries no idempotency key: the unique personnel number is what stops a repeated
  create (`:code_taken`-style refusal of the org employee).

  T-4407 (HR slice H1, build task B4; design `docs/bp/hr/h1-module-shell.md` sections 4.2 and 4.3)
  adds the change of a card and its change log.

  `update/4` writes the changed card fields (the record write is a whole-document replacement, so
  the merged document is written) in ONE transaction with the org employee's `full_name`, which
  stays equal to the three name parts (A-30), and with one audit line
  `hr_employee_card.updated` that names the changed fields, never their values (design 4.3). The
  rules of the create apply to the merged document; a dismissed card is read-only in H1
  (`{:error, :card_read_only}`, design 4.2) and a change with no new value writes nothing. The
  answer of a change carries the same `same_full_name` warning as the answer of a create (design
  4.2, A-31): the card that is changed is not "another card".

  `history/2` is the change log: the card is a versioned record, so the rows come from its own
  event history (`Letflow.Entities.RecordHistory.events_page/5`); the create event is the
  baseline and every later event is compared with the one before it, so a row is a CHANGE (who,
  when, field, old value, new value). A row names every field of the card document: the H1 fields
  and the deduction ticks of the merged H3 slice (an absent tick is an unticked one, so a tick
  that stays unticked is not a change). The answer carries `truncated`, so a cut log is never read
  as a whole one. No masking, encryption, reveal action or read log
  (D-277, postponed).

  ## The tax-deduction ticks (T-4434, HR slice H3 build task B5)

  `set_deductions/4` writes the nine yes/no ticks of the tax-deduction statement and the date of
  the statement on the card (D-267, В11); its own doc carries the rules.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ImportRow
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.RecordHistory
  alias Letflow.Entities.Records
  alias Letflow.Instances
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.TenantDay
  alias Letflow.Modules.Org
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @card "hr_employee_card"
  @employee "org_employee"
  @max_text_bytes 1000
  @default_limit 50
  @max_limit 200
  # The events of one card the change log reads (the route has no paging in H1).
  @history_limit 200

  @text_keys ~w(surname name patronymic birth_place citizenship id_doc_kind id_doc_number id_doc_issuer
                iin registration_address residence_address family_data education
                personal_email bank_name bank_bik bank_account)
  # The requisites of the employee (T-5357): optional, an empty text stays allowed; the bounds are
  # characters, as the web inputs count them; a byte bound of four times as much comes before any
  # per-character work (SF-01). Read by the readers of the card only.
  @requisite_chars %{
    "personal_email" => 254,
    "bank_name" => 200,
    "bank_bik" => 11,
    "bank_account" => 64
  }
  @date_keys ~w(birth_date id_doc_issue_date)
  @bool_keys ~w(pensioner disability)
  @enum_keys %{
    "gender" => ~w(female male),
    "status" => ~w(candidate working dismissed)
  }
  @card_keys @text_keys ++ @date_keys ++ @bool_keys ++ Map.keys(@enum_keys)
  @org_keys ~w(code org_unit_id position_id user_id)
  @create_keys @card_keys ++ @org_keys

  # T-4434 (B5): the nine yes/no ticks of the statement (named by the line's position) and the date.
  @deduction_ticks ~w(tax_deduction_1 tax_deduction_2 tax_deduction_3 tax_deduction_4
                      tax_deduction_5 tax_deduction_6 tax_deduction_7 tax_deduction_8
                      tax_deduction_9)
  @deduction_date "tax_deduction_statement_date"
  @deduction_keys @deduction_ticks ++ [@deduction_date]

  # The fields the change log compares: every field the card document carries. The H1 fields
  # (design 4.2) and the deduction ticks of H3 (the merged slice writes them onto the same card,
  # and the H3 design names the change log as the record of their old values).
  # T-4436 (H3 B3): the probation block, written by the hiring order and the "passed" mark only.
  @probation_keys ~w(probation_end_date probation_passed_date probation_passed_by)

  @archive_keys ~w(archived archived_at archived_by archive_reason)
  # T-4742 (the gui_review finding of 18 Dec 2026): the limit of the reason is a CHARACTER count, so
  # that it is the number the screen states (the textarea of the dialog accepts 1000 characters of any
  # script) and the number the refusal message names. The house pattern of the sibling reasons of the
  # module: the character limit, counted with String.length/1 (leave_movements.ex, timesheets.ex).
  @archive_reason_max_chars 1000
  # SF-01: the byte bound comes before any per-character work. It is eight bytes per character of the
  # limit, so a reason of the limit in any script (a Cyrillic character is two bytes, an emoji four)
  # passes it and only the character count decides.
  @archive_reason_bytes_max 8_000

  @log_keys @card_keys ++ @deduction_keys ++ @probation_keys ++ @archive_keys

  @doc "Creates the org employee and its HR card in one transaction."
  @spec create(String.t(), term(), %{actor_id: String.t()}) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, %{actor_id: actor} = _opts) when is_binary(prefix) do
    with :ok <- check_map(attrs),
         :ok <- check_keys(attrs),
         :ok <- check_card(prefix, attrs) do
      warnings = warnings(prefix, attrs, nil)

      Repo.transaction(fn ->
        with {:ok, emp} <- create_employee(prefix, attrs, actor),
             {:ok, card_id} <- create_card(prefix, attrs, emp["record_id"], actor),
             :ok <- audit(prefix, actor, card_id, attrs),
             {:ok, view} <- read(prefix, card_id) do
          Map.put(view, "warnings", warnings)
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc """
  One page of cards: `params` may carry `surname`, `iin`, `code` (exact), `surname_prefix` (the
  start of the surname), `limit` and `cursor` (a card record id). Archived cards (T-4742) are
  left out unless `archived` is `"true"`.
  Returns `{:ok, %{"items" => [...], "next_cursor" => id | nil}}`.
  """
  @spec list(String.t(), map()) :: {:ok, map()} | {:error, :invalid_filter}
  def list(prefix, params) when is_binary(prefix) and is_map(params) do
    with {:ok, limit} <- limit(params),
         {:ok, cursor} <- cursor(params),
         {:ok, filters} <- filters(prefix, params) do
      rows =
        Repo.all(page_query(filters, cursor, limit + 1, Map.get(params, "archived") == "true"),
          prefix: prefix
        )

      {page, rest} = Enum.split(rows, limit)
      employees = employees_by_id(prefix, page)

      items =
        for row <- page,
            do: view(to_map(row), Map.get(employees, row.field_values["org_employee_id"]))

      next = if rest == [], do: nil, else: List.last(page).record_id
      {:ok, %{"items" => items, "next_cursor" => next}}
    end
  end

  @doc "The card with record id `id`; `{:error, :not_found}` for an unknown or malformed id."
  @spec read(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def read(prefix, id) when is_binary(prefix) do
    with {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
         {:ok, emp} <- ReadApi.lookup(prefix, card["org_employee_id"], [@employee]) do
      {:ok, with_dismissal_date(prefix, view(card, emp))}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  Changes a card. `attrs` (string keys) carries the changed card fields; every other field keeps
  its stored value. The merged document is validated with the rules of the create, so a change
  that would break the card (an enum, the IIN, a date) is refused and writes nothing.

  Refusals: `{:error, :not_found}` (no card of this tenant with that id), `{:error,
  :card_read_only}` (a dismissed card is read-only in H1, design 4.2), `{:error,
  {:field_invalid, key}}` and `{:error, {:field_not_allowed, key}}` (a key that is not a card
  field: the org keys and `org_employee_id` belong to the org employee, not to the card).

  The org employee keeps its `full_name` equal to the three name parts (A-30): a change of
  `surname`, `name` or `patronymic` rewrites it in the same transaction. One audit line
  `hr_employee_card.updated` names the changed fields, never their values (design 4.3). A change
  with no new value writes nothing (no event, no audit line).
  """
  @spec update(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def update(prefix, id, attrs, %{actor_id: actor} = opts) when is_binary(prefix) do
    with :ok <- check_map(attrs),
         :ok <- check_update_keys(attrs),
         {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
         :ok <- check_writable(card),
         merged = merge_card(card, attrs),
         :ok <- check_card(prefix, merged) do
      changed = changed_fields(card, merged)

      if changed == [] do
        with {:ok, view} <- read(prefix, id) do
          {:ok, Map.put(view, "warnings", warnings(prefix, merged, card["record_id"]))}
        end
      else
        Repo.transaction(fn ->
          with :ok <- write_card(prefix, card, merged, actor),
               :ok <- sync_employee_name(prefix, card, merged, opts),
               :ok <- audit_update(prefix, actor, card["record_id"], changed),
               {:ok, view} <- read(prefix, card["record_id"]) do
            Map.put(view, "warnings", warnings(prefix, merged, card["record_id"]))
          else
            {:error, reason} -> Repo.rollback(reason)
          end
        end)
      end
    end
  end

  @doc """
  The change log of a card: one row per changed field, oldest first -- who, when, field, old
  value, new value. The card is a versioned record, so the rows come from its own event history
  (`Letflow.Entities.RecordHistory.events_page/5`): the create event is the baseline and every
  later event is compared with the one before it, so a row is a CHANGE and the old value is the
  previous event's value.

  The answer carries `truncated` (true when the card has more events than the page holds), so a
  caller never reads a cut log as a whole one -- the same shape as the order list.

  `{:error, :not_found}` for an id that is not a card of this tenant (INV-5: the same answer as
  for an unknown id).
  """
  @spec history(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def history(prefix, id) when is_binary(prefix) do
    with {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
         {:ok, events} <-
           RecordHistory.events_page(prefix, @card, card["record_id"], nil, @history_limit + 1) do
      {page, rest} = Enum.split(events, @history_limit)
      {:ok, %{"items" => rows(page, prefix), "truncated" => rest != []}}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  The "probation passed" mark (T-4436, H3 B3; design section 5): the date (today) and who, with no
  document (В10). Allowed only while the card is `working`, has a probation and no mark yet:
  `:not_working`, `:no_probation`, `:already_passed`; `:not_found` as for any other card. One audit
  line `hr_employee_card.probation_passed`; the change log is the record history.
  """
  @spec mark_probation_passed(String.t(), term(), Ecto.UUID.t()) ::
          {:ok, map()} | {:error, term()}
  def mark_probation_passed(prefix, id, actor) when is_binary(prefix) do
    with {:ok, %{"record_id" => record_id}} <- ReadApi.lookup(prefix, id, [@card]) do
      with_card_lock(prefix, record_id, fn -> mark(prefix, record_id, actor) end)
    end
  end

  @doc """
  Archives a card (T-4742, SR-15; owner D-283/D-284). There is NO delete of a personnel card:
  the card carries personal data and the orders and registers reference it, and the HR owner
  answer of 7 Dec 2026 (В9, `docs/bp/hr/README.md`, A-21 and `controls.md`: "no deletion for now,
  no erase function") keeps every card. An archived card is hidden from the list by default,
  read-only, and can be restored.

  `reason` is required (a text of at most #{@archive_reason_max_chars} characters, the unit the
  screen states and the unit the refusal message names; the byte bound of the body comes before the
  per-character work). The change log of the card (record history) carries who, when and why: the
  `archived`, `archived_at`, `archived_by` and `archive_reason` fields. One audit line
  `hr_employee_card.updated` names the fields, never the reason.

  Refusals: `:not_found` (unknown or foreign id), `:reason_required`, `:reason_too_long`,
  `:already_archived`, `:card_read_only` (a dismissed card is read-only, like on every other
  write path of the card: the screen does not offer the action on it either).
  """
  @spec archive(String.t(), term(), term(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def archive(prefix, id, reason, actor) when is_binary(prefix) do
    with {:ok, text} <- check_archive_reason(reason),
         {:ok, %{"record_id" => record_id}} <- ReadApi.lookup(prefix, id, [@card]) do
      with_card_lock(prefix, record_id, fn -> archive_locked(prefix, record_id, text, actor) end)
    end
  end

  @doc """
  Restores an archived card: the `archived` fields are cleared (the change log keeps who archived
  it and why). Refusals: `:not_found`, `:not_archived`.
  """
  @spec restore(String.t(), term(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def restore(prefix, id, actor) when is_binary(prefix) do
    with {:ok, %{"record_id" => record_id}} <- ReadApi.lookup(prefix, id, [@card]) do
      with_card_lock(prefix, record_id, fn -> restore_locked(prefix, record_id, actor) end)
    end
  end

  defp archive_locked(prefix, id, reason, actor) do
    with {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
         :ok <- check_not_archived(card),
         :ok <- check_writable(card) do
      values =
        card
        |> Map.drop(["record_id", "entity_type"])
        |> Map.merge(%{
          "archived" => true,
          "archived_at" => Date.to_iso8601(TenantDay.today(prefix)),
          "archived_by" => actor,
          "archive_reason" => reason
        })

      write_archive(prefix, id, values, actor)
    end
  end

  defp restore_locked(prefix, id, actor) do
    with {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
         true <- archived?(card) || {:error, :not_archived} do
      values =
        card
        |> Map.drop(["record_id", "entity_type", "archived_at", "archived_by", "archive_reason"])
        |> Map.put("archived", false)

      write_archive(prefix, id, values, actor)
    end
  end

  defp write_archive(prefix, id, values, actor) do
    Repo.transaction(fn ->
      with {:ok, _} <- update_card(prefix, id, values, actor),
           :ok <- audit_update(prefix, actor, id, @archive_keys),
           {:ok, view} <- read(prefix, id) do
        view
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp archived?(card), do: Map.get(card, "archived") == true

  defp check_not_archived(card),
    do: if(archived?(card), do: {:error, :already_archived}, else: :ok)

  defp check_archive_reason(reason)
       when is_binary(reason) and byte_size(reason) <= @archive_reason_bytes_max do
    text = String.trim(reason)

    cond do
      not String.valid?(text) -> {:error, :reason_required}
      text == "" -> {:error, :reason_required}
      String.length(text) > @archive_reason_max_chars -> {:error, :reason_too_long}
      true -> {:ok, text}
    end
  end

  defp check_archive_reason(reason) when is_binary(reason), do: {:error, :reason_too_long}

  defp check_archive_reason(_), do: {:error, :reason_required}

  @doc """
  Runs `fun` while this session holds the lock of one card, so a check of the card and the write
  that depends on it cannot interleave with another caller's (T-4436).
  """
  @spec with_card_lock(String.t(), Ecto.UUID.t(), (-> result)) :: result when result: var
  def with_card_lock(prefix, card_id, fun) do
    key = "hr_card:" <> prefix <> ":" <> card_id

    Repo.checkout(fn ->
      Repo.query!("SELECT pg_advisory_lock(hashtextextended($1, 0))", [key])

      try do
        fun.()
      after
        Repo.query!("SELECT pg_advisory_unlock(hashtextextended($1, 0))", [key])
      end
    end)
  end

  defp mark(prefix, id, actor) do
    with {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
         :ok <- check_probation_open(card) do
      values =
        card
        |> Map.drop(["record_id", "entity_type"])
        |> Map.merge(%{
          "probation_passed_date" => Date.to_iso8601(TenantDay.today(prefix)),
          "probation_passed_by" => actor
        })

      Repo.transaction(fn ->
        with {:ok, _} <- update_card(prefix, card["record_id"], values, actor),
             :ok <- audit_probation(prefix, actor, card["record_id"]),
             {:ok, view} <- read(prefix, card["record_id"]) do
          view
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  @doc """
  Writes the tax-deduction ticks of a card (T-4434, H3 build task B5; design
  `docs/bp/hr/h3-hiring.md` sections 3 (step 4) and 4).

  `attrs` carries the nine ticks of the statement (`tax_deduction_1` .. `tax_deduction_9`, each
  `true` or `false`) and the date of the statement (`tax_deduction_statement_date`, an ISO date not
  in the future). The body IS the statement: a tick the body does not carry is written unticked and
  the date the body does not carry is cleared, so the same body always gives the same card; a body
  equal to the stored statement writes nothing at all (no version, no audit line) and answers the
  card. The nine fields are named by the line's position on the Ministry form (annex 1 of the order
  of the Minister of Finance of 1 Feb 2018 No. 102; the wording of each line is not in this
  repository): the print task binds the label of each line to its field.

  Refusals write nothing: `:not_found` (an unknown, foreign or other-type id: INV-5, INV-10),
  `:card_read_only` (a dismissed card), `{:field_invalid, key}` (a tick that is not a boolean, a
  date that is not an ISO date, a date in the future) and `{:field_not_allowed, key}` (a key that
  is not a tick and not the date). The tenant is the `prefix` only (INV-1); the actor comes from
  the server-resolved principal.

  One audit line `hr_employee_card.deductions_changed` is appended in the same transaction; it
  names the fields of the statement and carries no value (which deduction an employee claims is
  personal data and stays out of the tenant-wide audit chain: BP-HR-03, controls.md section 5).
  The change log of the record is the version event the write appends (the old values stay there,
  and only the Chief HR Officer reads them).
  """
  @spec set_deductions(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def set_deductions(prefix, id, attrs, opts) when is_binary(prefix) and is_map(opts) do
    with :ok <- check_map(attrs),
         :ok <- check_deduction_keys(attrs),
         :ok <- check_deduction_values(prefix, attrs),
         {:ok, card} <- ReadApi.lookup(prefix, id, [@card]),
         :ok <- check_writable(card) do
      write_deductions(prefix, card, attrs, opts)
    end
  end

  # -- write ------------------------------------------------------------------------------------

  defp create_employee(prefix, attrs, actor) do
    full_name =
      ~w(surname name patronymic)
      |> Enum.map(&Map.get(attrs, &1))
      |> Enum.reject(&(is_nil(&1) or &1 == ""))
      |> Enum.join(" ")

    emp_attrs =
      attrs
      |> Map.take(@org_keys)
      |> Map.put("full_name", full_name)
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)
      |> Map.new()

    opts = %{actor_id: actor, idempotency_key: "hr-card-employee:" <> Ecto.UUID.generate()}
    Org.create_employee(prefix, emp_attrs, opts)
  end

  defp create_card(prefix, attrs, employee_id, actor) do
    fv =
      attrs
      |> Map.take(@card_keys)
      |> Enum.reject(fn {_k, v} -> is_nil(v) end)
      |> Map.new()
      |> Map.put("org_employee_id", employee_id)

    entry = %{
      entity_type: @card,
      field_values: fv,
      actor_id: actor,
      idempotency_key: "hr-card:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.create_record(entry, prefix, ManagedTypes.owner_for!(Hr)) do
      {:ok, %{record: record}} -> {:ok, record.record_id}
      {:error, _} = err -> err
    end
  end

  # INV-8: Audit raises on a database failure; the rescue turns it into a refusal.
  defp audit(prefix, actor, card_id, attrs) do
    entry = %{
      actor_id: actor,
      action: "hr_employee_card.created",
      resource_type: @card,
      resource_id: card_id,
      before_state: nil,
      after_state: %{"fields" => attrs |> Map.take(@card_keys) |> Map.keys() |> Enum.sort()}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # The card is written as a whole document (the record write replaces it).
  defp write_card(prefix, card, merged, actor) do
    attrs = %{
      entity_type: @card,
      record_id: card["record_id"],
      field_values: merged,
      actor_id: actor,
      idempotency_key: "hr-card:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.update_record(attrs, prefix, ManagedTypes.owner_for!(Hr)) do
      {:ok, _} -> :ok
      {:error, {:record_not_found, _}} -> {:error, :not_found}
      {:error, {:record_already_deleted, _}} -> {:error, :not_found}
      {:error, _} = err -> err
    end
  end

  # A-30: the org employee's `full_name` stays equal to the three name parts.
  defp sync_employee_name(prefix, card, merged, opts) do
    if full_name(card) == full_name(merged) do
      :ok
    else
      attrs = %{"full_name" => full_name(merged)}

      case Org.update_employee(prefix, card["org_employee_id"], attrs, org_opts(opts)) do
        {:ok, _} -> :ok
        {:error, reason} -> {:error, reason}
      end
    end
  end

  # The org write needs its own idempotency key (the org context raises without one).
  defp org_opts(opts) do
    %{
      actor_id: Map.get(opts, :actor_id),
      idempotency_key: "hr-card-employee:" <> Ecto.UUID.generate()
    }
  end

  # The append-only audit chain gets the fact and the changed field NAMES, never the values
  # (design 4.3; the org module does the same for the employee name).
  defp audit_update(prefix, actor, card_id, fields) do
    entry = %{
      actor_id: actor,
      action: "hr_employee_card.updated",
      resource_type: @card,
      resource_id: card_id,
      before_state: nil,
      after_state: %{"fields" => Enum.sort(fields)}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # T-4434 (B5): the write of the ticks. The whole document is written (the records pipeline
  # replaces it), so the stored card is the base and only the ten deduction fields move.
  defp write_deductions(prefix, card, attrs, opts) do
    values = deduction_values(card, attrs)

    if same_statement?(card, values) do
      read(prefix, card["record_id"])
    else
      actor = Map.get(opts, :actor_id)

      Repo.transaction(fn ->
        with {:ok, _} <- update_card(prefix, card["record_id"], values, actor),
             :ok <- audit_deductions(prefix, actor, card["record_id"]) do
          case read(prefix, card["record_id"]) do
            {:ok, view} -> view
            {:error, reason} -> Repo.rollback(reason)
          end
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  defp update_card(prefix, id, values, actor) do
    attrs = %{
      entity_type: @card,
      record_id: id,
      field_values: values,
      actor_id: actor,
      idempotency_key: "hr-card-deductions:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.update_record(attrs, prefix, ManagedTypes.owner_for!(Hr)) do
      {:ok, _} -> {:ok, id}
      {:error, _} = err -> err
    end
  end

  # INV-8: Audit raises on a database failure; the rescue turns it into a refusal. The line names
  # the fields and nothing else: which deduction an employee claims is personal data and stays out
  # of the tenant-wide audit chain (controls.md section 5).
  defp audit_deductions(prefix, actor, card_id) do
    entry = %{
      actor_id: actor,
      action: "hr_employee_card.deductions_changed",
      resource_type: @card,
      resource_id: card_id,
      before_state: nil,
      after_state: %{"fields" => Enum.sort(@deduction_keys)}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # The stored card with the ten deduction fields replaced by the body (an absent tick is unticked,
  # an absent date leaves the document).
  defp check_probation_open(%{"status" => status}) when status != "working",
    do: {:error, :not_working}

  defp check_probation_open(%{"probation_passed_date" => date}) when is_binary(date),
    do: {:error, :already_passed}

  defp check_probation_open(%{"probation_end_date" => date}) when is_binary(date), do: :ok
  defp check_probation_open(_card), do: {:error, :no_probation}

  defp audit_probation(prefix, actor, card_id) do
    entry = %{
      actor_id: actor,
      action: "hr_employee_card.probation_passed",
      resource_type: @card,
      resource_id: card_id,
      before_state: nil,
      after_state: %{"fields" => ~w(probation_passed_by probation_passed_date)}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  defp deduction_values(card, attrs) do
    ticks = Map.new(@deduction_ticks, fn key -> {key, Map.get(attrs, key) == true} end)
    date = Map.get(attrs, @deduction_date)

    card
    |> Map.drop(["record_id", "entity_type"])
    |> Map.merge(ticks)
    |> then(fn values ->
      if date,
        do: Map.put(values, @deduction_date, date),
        else: Map.delete(values, @deduction_date)
    end)
  end

  # True when the body says the same statement as the stored card (an absent tick is an unticked one).
  defp same_statement?(card, values) do
    ticks? =
      Enum.all?(@deduction_ticks, fn key -> claimed?(card, key) == claimed?(values, key) end)

    ticks? and Map.get(card, @deduction_date) == Map.get(values, @deduction_date)
  end

  defp claimed?(document, key), do: Map.get(document, key) == true

  # -- checks -----------------------------------------------------------------------------------

  defp check_map(attrs) when is_map(attrs), do: :ok
  defp check_map(_), do: {:error, {:field_invalid, "attrs"}}

  defp check_keys(attrs) do
    case Enum.find(Map.keys(attrs), &(&1 not in @create_keys)) do
      nil -> :ok
      key when is_binary(key) -> {:error, {:field_not_allowed, key}}
      _ -> {:error, {:field_invalid, "attrs"}}
    end
  end

  # A change carries the card fields only: the org keys and `org_employee_id` belong to the org
  # employee, not to the card (the org employee is moved by the org module, not by the card).
  defp check_update_keys(attrs) do
    case Enum.find(Map.keys(attrs), &(&1 not in @card_keys)) do
      nil -> :ok
      key when is_binary(key) -> {:error, {:field_not_allowed, key}}
      _ -> {:error, {:field_invalid, "attrs"}}
    end
  end

  # The stored card fields (the record id and the type are not fields of the document).
  defp merge_card(card, attrs) do
    card
    |> Map.drop(["record_id", "entity_type"])
    |> Map.merge(attrs)
  end

  defp changed_fields(card, merged) do
    for key <- @card_keys, Map.get(card, key) != Map.get(merged, key), do: key
  end

  defp full_name(card) do
    ~w(surname name patronymic)
    |> Enum.map(&Map.get(card, &1))
    |> Enum.reject(&(is_nil(&1) or &1 == ""))
    |> Enum.join(" ")
  end

  defp check_card(prefix, attrs) do
    with :ok <- required_text(attrs, "surname"),
         :ok <- required_text(attrs, "name"),
         :ok <- first_error(@text_keys, &check_text(attrs, &1)),
         :ok <- first_error(Map.keys(@enum_keys), &check_enum(attrs, &1)),
         :ok <- first_error(@bool_keys, &check_bool(attrs, &1)),
         :ok <- check_iin(Map.get(attrs, "iin")),
         :ok <- first_error(Map.keys(@requisite_chars), &check_requisite(attrs, &1)),
         {:ok, birth} <- check_date(attrs, "birth_date"),
         {:ok, issued} <- check_date(attrs, "id_doc_issue_date") do
      cond do
        birth && Date.compare(birth, TenantDay.today(prefix)) == :gt ->
          {:error, {:field_invalid, "birth_date"}}

        birth && issued && Date.compare(issued, birth) == :lt ->
          {:error, {:field_invalid, "id_doc_issue_date"}}

        true ->
          :ok
      end
    end
  end

  defp first_error(keys, fun),
    do: Enum.find_value(keys, :ok, fn k -> if (r = fun.(k)) != :ok, do: r end)

  defp required_text(attrs, key) do
    case Map.get(attrs, key) do
      v when is_binary(v) and byte_size(v) <= @max_text_bytes ->
        if String.trim(v) == "", do: {:error, {:field_invalid, key}}, else: :ok

      _ ->
        {:error, {:field_invalid, key}}
    end
  end

  defp check_text(attrs, key) do
    case Map.get(attrs, key) do
      nil -> :ok
      v when is_binary(v) and byte_size(v) <= @max_text_bytes -> :ok
      _ -> {:error, {:field_invalid, key}}
    end
  end

  defp check_requisite(attrs, key) do
    value = Map.get(attrs, key)

    cond do
      value in [nil, ""] ->
        :ok

      is_binary(value) and byte_size(value) <= @requisite_chars[key] * 4 and String.valid?(value) and
        String.length(value) <= @requisite_chars[key] and
          (key != "personal_email" or ImportRow.email?(value)) ->
        :ok

      true ->
        {:error, {:field_invalid, key}}
    end
  end

  defp check_enum(attrs, key) do
    if Map.get(attrs, key) in @enum_keys[key], do: :ok, else: {:error, {:field_invalid, key}}
  end

  defp check_bool(attrs, key) do
    if Map.get(attrs, key) in [nil, true, false], do: :ok, else: {:error, {:field_invalid, key}}
  end

  # `\z`, not `$`: a trailing newline fails. The byte bound comes first: the pattern is
  # per-character work on a value of the request (SF-01).
  defp check_iin(nil), do: :ok

  defp check_iin(iin) when is_binary(iin) and byte_size(iin) <= 12,
    do: if(Regex.match?(~r/\A[0-9]{12}\z/, iin), do: :ok, else: {:error, {:field_invalid, "iin"}})

  defp check_iin(_), do: {:error, {:field_invalid, "iin"}}

  defp check_date(attrs, key) do
    case Map.get(attrs, key) do
      nil ->
        {:ok, nil}

      v when is_binary(v) and byte_size(v) <= 10 ->
        case Date.from_iso8601(v) do
          {:ok, date} -> {:ok, date}
          _ -> {:error, {:field_invalid, key}}
        end

      _ ->
        {:error, {:field_invalid, key}}
    end
  end

  # --- the tax-deduction ticks (T-4434, B5) ----------------------------------------------------

  defp check_deduction_keys(attrs) do
    case Enum.find(Map.keys(attrs), &(&1 not in @deduction_keys)) do
      nil -> :ok
      key when is_binary(key) -> {:error, {:field_not_allowed, key}}
      _ -> {:error, {:field_invalid, "attrs"}}
    end
  end

  # A tick is `true` or `false`; the date is an ISO date and not after the day of the tenant (the rule of the
  # birth date: a statement is written on the day it is signed).
  defp check_deduction_values(prefix, attrs) do
    with :ok <- first_error(@deduction_ticks, &check_tick(attrs, &1)),
         {:ok, date} <- check_date(attrs, @deduction_date) do
      if date && Date.compare(date, TenantDay.today(prefix)) == :gt,
        do: {:error, {:field_invalid, @deduction_date}},
        else: :ok
    end
  end

  # A tick the body does not carry is unticked; one it carries is `true` or `false` (a null is a
  # refusal, not an unticked box).
  defp check_tick(attrs, key) do
    case Map.fetch(attrs, key) do
      :error -> :ok
      {:ok, v} when is_boolean(v) -> :ok
      {:ok, _} -> {:error, {:field_invalid, key}}
    end
  end

  # A dismissed card is read-only (BP-HR-03, В9: no erase function, the data is kept).
  @doc false
  @spec check_writable(map()) :: :ok | {:error, :card_read_only}
  def check_writable(%{"status" => "dismissed"}), do: {:error, :card_read_only}
  def check_writable(%{"archived" => true}), do: {:error, :card_read_only}
  def check_writable(_card), do: :ok

  # -- warnings, list helpers, views ------------------------------------------------------------

  # The same surname, name and patronymic as ANOTHER card is a warning in the answer, not a
  # refusal (design 4.2, A-31). The card that is changed is not "another card": `exclude_id`
  # is its record id (nil on create, where no card exists yet).
  defp warnings(prefix, attrs, exclude_id) do
    names = Enum.map(~w(surname name patronymic), &Map.get(attrs, &1))

    query =
      from(r in Latest,
        where:
          r.entity_type == ^@card and not r.deleted and
            fragment("?->>'surname' = ?", r.field_values, ^Enum.at(names, 0)) and
            fragment("?->>'name' = ?", r.field_values, ^Enum.at(names, 1)) and
            fragment(
              "coalesce(?->>'patronymic', '') = ?",
              r.field_values,
              ^(Enum.at(names, 2) || "")
            )
      )

    query =
      case exclude_id do
        nil -> query
        id -> from(r in query, where: r.record_id != ^id)
      end

    if Repo.exists?(query, prefix: prefix), do: ["same_full_name"], else: []
  end

  defp limit(params) do
    case Map.get(params, "limit") do
      nil ->
        {:ok, @default_limit}

      v when is_binary(v) ->
        case Integer.parse(v) do
          {n, ""} when n in 1..@max_limit -> {:ok, n}
          _ -> {:error, :invalid_filter}
        end

      _ ->
        {:error, :invalid_filter}
    end
  end

  defp cursor(params) do
    case Map.get(params, "cursor") do
      nil -> {:ok, nil}
      v when is_binary(v) -> with :error <- Ecto.UUID.cast(v), do: {:error, :invalid_filter}
      _ -> {:error, :invalid_filter}
    end
  end

  # The filters of the list: {field, value, mode}. `:exact` matches the whole value, `:prefix`
  # matches its start (the picker of the employee searches a surname by its prefix, SR-15).
  # The parameter of the prefix is `surname_prefix`; the field it filters is the `surname`.
  defp filters(prefix, params) do
    exact = for k <- ~w(surname iin), v = Map.get(params, k), do: {k, v, :exact}

    surname_prefix = Map.get(params, "surname_prefix")
    starts = if is_nil(surname_prefix), do: [], else: [{"surname", surname_prefix, :prefix}]
    given = exact ++ starts

    cond do
      Enum.any?(given, fn {_, v, _} -> not is_binary(v) end) ->
        {:error, :invalid_filter}

      not is_nil(Map.get(params, "code")) and not is_binary(Map.get(params, "code")) ->
        {:error, :invalid_filter}

      is_binary(Map.get(params, "code")) ->
        {:ok, given ++ [{"org_employee_id", employee_id_by_code(prefix, params["code"]), :exact}]}

      true ->
        {:ok, given}
    end
  end

  # A code that names no employee matches no card (the nil id matches nothing).
  defp employee_id_by_code(prefix, code) do
    Repo.one(
      from(r in Latest,
        where:
          r.entity_type == ^@employee and not r.deleted and
            fragment("?->>'code' = ?", r.field_values, ^code),
        select: r.record_id,
        limit: 1
      ),
      prefix: prefix
    )
  end

  defp page_query(filters, cursor, limit, with_archived) do
    base =
      from(r in Latest,
        where: r.entity_type == ^@card and not r.deleted,
        order_by: r.record_id,
        limit: ^limit
      )

    base = if cursor, do: from(r in base, where: r.record_id > ^cursor), else: base

    base =
      if with_archived,
        do: base,
        else:
          from(r in base,
            where: fragment("coalesce(?->>'archived', 'false') <> 'true'", r.field_values)
          )

    Enum.reduce(filters, base, fn
      {_key, "", :prefix}, q ->
        # a blank prefix filters nothing out (it is no filter at all)
        q

      {key, value, :prefix}, q ->
        value = if is_nil(value), do: "", else: to_string(value)

        from(r in q, where: fragment("starts_with(?->>?, ?)", r.field_values, ^key, ^value))

      {key, value, _exact}, q ->
        value = if is_nil(value), do: "", else: to_string(value)
        from(r in q, where: fragment("?->>? = ?", r.field_values, ^key, ^value))
    end)
  end

  defp employees_by_id(prefix, rows) do
    ids = rows |> Enum.map(& &1.field_values["org_employee_id"]) |> Enum.flat_map(&cast_id/1)

    from(r in Latest,
      where: r.entity_type == ^@employee and not r.deleted and r.record_id in ^ids
    )
    |> Repo.all(prefix: prefix)
    |> Map.new(fn r -> {r.record_id, to_map(r)} end)
  end

  defp cast_id(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> [uuid]
      :error -> []
    end
  end

  defp to_map(%Latest{} = row),
    do:
      Map.merge(row.field_values, %{
        "record_id" => row.record_id,
        "entity_type" => row.entity_type
      })

  # -- change log ------------------------------------------------------------------------------

  # One row per changed field: the create event is the baseline, every later event is compared
  # with the one before it (the pairs are the consecutive events of the card).
  defp rows(events, prefix) do
    names = Instances.actor_display_names(events, prefix: prefix)

    events
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.flat_map(fn
      [previous, current] -> diff(previous, current, names)
      _one -> []
    end)
  end

  defp diff(previous, current, names) do
    before = field_values(previous)
    after_ = field_values(current)

    for key <- @log_keys,
        changed?(key, before, after_),
        do: %{
          "field" => key,
          "old_value" => Map.get(before, key),
          "new_value" => Map.get(after_, key),
          "actor_id" => current.actor_id,
          "actor_display_name" => Map.get(names, current.actor_id),
          "changed_at" => DateTime.to_iso8601(current.created_at)
        }
  end

  # The stored document of the event (the payload of a record event).
  defp field_values(%{payload: %{"field_values" => values}}) when is_map(values), do: values
  defp field_values(_event), do: %{}

  # A tick that was absent and is now unticked is not a change: an absent tick is an unticked one
  # (the rule of the statement write, `same_statement?/2`). Every other field is compared by its
  # value.
  defp changed?(key, before, after_) do
    if key in @deduction_ticks do
      claimed?(before, key) != claimed?(after_, key)
    else
      Map.get(before, key) != Map.get(after_, key)
    end
  end

  defp view(card, emp) do
    emp = emp || %{}

    card
    |> Map.delete("entity_type")
    |> Map.put("personnel_number", emp["code"])
    |> Map.put("org_unit_id", emp["org_unit_id"])
    |> Map.put("position_id", emp["position_id"])
    |> Map.put("user_id", emp["user_id"])
  end

  # T-4452: the read of one dismissed card carries the last working day of its dismissal order.
  defp with_dismissal_date(prefix, %{"status" => "dismissed", "record_id" => id} = view) do
    case Hr.DismissalEffects.date(prefix, id) do
      nil -> view
      date -> Map.put(view, "dismissal_date", date)
    end
  end

  defp with_dismissal_date(_prefix, view), do: view
end
