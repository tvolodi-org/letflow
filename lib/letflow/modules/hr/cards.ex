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
  The request carries no idempotency key: the unique personnel number is what stops a repeated
  create (`:code_taken`-style refusal of the org employee).

  ## The tax-deduction ticks (T-4434, HR slice H3 build task B5)

  `set_deductions/4` writes the nine yes/no ticks of the tax-deduction statement and the date of
  the statement on the card (D-267, В11: the ticks are stored on the card, so the statement prints
  prefilled the next time). The nine fields are named by the line's position on the Ministry form
  (annex 1 of the order of the Minister of Finance of 1 Feb 2018 No. 102), the wording of each line
  is not in this repository; see `set_deductions/4`.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Org
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @card "hr_employee_card"
  @employee "org_employee"
  @max_text_bytes 1000
  @default_limit 50
  @max_limit 200

  @text_keys ~w(surname name patronymic birth_place citizenship id_doc_kind id_doc_number id_doc_issuer
                iin registration_address residence_address family_data education)
  @date_keys ~w(birth_date id_doc_issue_date)
  @bool_keys ~w(pensioner disability)
  @enum_keys %{
    "gender" => ~w(female male),
    "status" => ~w(candidate working dismissed)
  }
  @card_keys @text_keys ++ @date_keys ++ @bool_keys ++ Map.keys(@enum_keys)
  @org_keys ~w(code org_unit_id position_id user_id)
  @create_keys @card_keys ++ @org_keys

  # T-4434 (B5): the tax-deduction ticks of the statement (nine yes/no fields, named by the
  # line's position on the Ministry form) and the date of the statement.
  @deduction_ticks ~w(tax_deduction_1 tax_deduction_2 tax_deduction_3 tax_deduction_4
                      tax_deduction_5 tax_deduction_6 tax_deduction_7 tax_deduction_8
                      tax_deduction_9)
  @deduction_date "tax_deduction_statement_date"
  @deduction_keys @deduction_ticks ++ [@deduction_date]

  @doc "Creates the org employee and its HR card in one transaction."
  @spec create(String.t(), term(), %{actor_id: String.t()}) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, %{actor_id: actor} = _opts) when is_binary(prefix) do
    with :ok <- check_map(attrs),
         :ok <- check_keys(attrs),
         :ok <- check_card(attrs) do
      warnings = warnings(prefix, attrs)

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
  One page of cards: `params` may carry `surname`, `iin`, `code` (exact), `limit` and `cursor`
  (a card record id). Returns `{:ok, %{"items" => [...], "next_cursor" => id | nil}}`.
  """
  @spec list(String.t(), map()) :: {:ok, map()} | {:error, :invalid_filter}
  def list(prefix, params) when is_binary(prefix) and is_map(params) do
    with {:ok, limit} <- limit(params),
         {:ok, cursor} <- cursor(params),
         {:ok, filters} <- filters(prefix, params) do
      rows = Repo.all(page_query(filters, cursor, limit + 1), prefix: prefix)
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
      {:ok, view(card, emp)}
    else
      _ -> {:error, :not_found}
    end
  end

  @doc """
  Writes the tax-deduction ticks of a card (T-4434, HR slice H3 build task B5; design
  `docs/bp/hr/h3-hiring.md` sections 3 (step 4) and 4).

  `attrs` carries the nine ticks of the statement (`tax_deduction_1` .. `tax_deduction_9`, each
  `true` or `false`) and the date of the statement (`tax_deduction_statement_date`, an ISO date).
  The body IS the statement: a tick the body does not carry is written unticked and the date the
  body does not carry is cleared, so the same body always gives the same card. A body equal to the
  stored statement writes nothing at all (no version, no audit line) and answers the card.

  The nine fields are named by the line's position on the Ministry form (annex 1 of the order of
  the Minister of Finance of 1 Feb 2018 No. 102; the wording of each line is not in this
  repository): the print task binds the label of each line to the field of its position.

  Refusals write nothing: `:not_found` (an unknown, foreign or other-type id: INV-5, INV-10),
  `:card_read_only` (a dismissed card), `{:field_invalid, key}` (a tick that is not a boolean, a
  date that is not an ISO date, a date in the future) and `{:field_not_allowed, key}` (a key that
  is not a tick and not the date). The tenant is the `prefix` only (INV-1); the actor comes from
  the server-resolved principal.

  One audit line `hr_employee_card.deductions_changed` is appended in the same transaction as the
  write; it names the fields of the statement and carries no value (which deduction an employee
  claims is personal data and stays out of the tenant-wide audit chain: BP-HR-03, controls.md
  section 5). The change log of the record is the version event the write appends (the old values
  stay there, and only the Chief HR Officer reads them).
  """
  @spec set_deductions(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def set_deductions(prefix, id, attrs, opts) when is_binary(prefix) and is_map(opts) do
    with :ok <- check_map(attrs),
         :ok <- check_deduction_keys(attrs),
         :ok <- check_deduction_values(attrs),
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

  # T-4434 (B5): the write of the tax-deduction ticks. The whole document is written (the
  # records pipeline replaces it), so the stored card is the base and only the ten deduction
  # fields are replaced. A body that says the same statement as the stored one writes nothing.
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

  # INV-8: Audit raises on a database failure; the rescue turns it into a refusal.
  #
  # The line names the fields of the statement and nothing else: which deduction an employee
  # claims is personal data and stays out of the tenant-wide audit chain (controls.md section 5);
  # the values are in the record's own change log, which only the Chief HR Officer reads.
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

  # The stored card with the ten deduction fields replaced by the body: a tick the body does not
  # carry is unticked, the date the body does not carry is cleared (the key leaves the document).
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

  # True when the body says the same statement as the stored card: an absent tick and an unticked
  # one are the same (no claim), so only a ticked box or a date can differ.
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

  defp check_card(attrs) do
    with :ok <- required_text(attrs, "surname"),
         :ok <- required_text(attrs, "name"),
         :ok <- first_error(@text_keys, &check_text(attrs, &1)),
         :ok <- first_error(Map.keys(@enum_keys), &check_enum(attrs, &1)),
         :ok <- first_error(@bool_keys, &check_bool(attrs, &1)),
         :ok <- check_iin(Map.get(attrs, "iin")),
         {:ok, birth} <- check_date(attrs, "birth_date"),
         {:ok, issued} <- check_date(attrs, "id_doc_issue_date") do
      cond do
        birth && Date.compare(birth, Date.utc_today()) == :gt ->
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

  defp check_enum(attrs, key) do
    if Map.get(attrs, key) in @enum_keys[key], do: :ok, else: {:error, {:field_invalid, key}}
  end

  defp check_bool(attrs, key) do
    if Map.get(attrs, key) in [nil, true, false], do: :ok, else: {:error, {:field_invalid, key}}
  end

  # `\z`, not `$`: a trailing newline fails.
  defp check_iin(nil), do: :ok

  defp check_iin(iin) when is_binary(iin),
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

  # A tick is `true` or `false`; the date is an ISO date and not in the future (the same rule as
  # the birth date of the card: a statement is written on the day it is signed).
  defp check_deduction_values(attrs) do
    with :ok <- first_error(@deduction_ticks, &check_tick(attrs, &1)),
         {:ok, date} <- check_date(attrs, @deduction_date) do
      if date && Date.compare(date, Date.utc_today()) == :gt,
        do: {:error, {:field_invalid, @deduction_date}},
        else: :ok
    end
  end

  # A tick the body does not carry is unticked; a tick it carries is `true` or `false` (a null
  # is a refusal, not an unticked box).
  defp check_tick(attrs, key) do
    case Map.fetch(attrs, key) do
      :error -> :ok
      {:ok, v} when is_boolean(v) -> :ok
      {:ok, _} -> {:error, {:field_invalid, key}}
    end
  end

  # A dismissed card is read-only (BP-HR-03, В9: no erase function, the data is kept).
  defp check_writable(%{"status" => "dismissed"}), do: {:error, :card_read_only}
  defp check_writable(_card), do: :ok

  # -- warnings, list helpers, views ------------------------------------------------------------

  defp warnings(prefix, attrs) do
    names = Enum.map(~w(surname name patronymic), &Map.get(attrs, &1))

    same? =
      Repo.exists?(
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
        ),
        prefix: prefix
      )

    if same?, do: ["same_full_name"], else: []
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

  defp filters(prefix, params) do
    exact = for k <- ~w(surname iin), v = Map.get(params, k), do: {k, v}

    cond do
      Enum.any?(exact, fn {_, v} -> not is_binary(v) end) ->
        {:error, :invalid_filter}

      not is_nil(Map.get(params, "code")) and not is_binary(Map.get(params, "code")) ->
        {:error, :invalid_filter}

      is_binary(Map.get(params, "code")) ->
        {:ok, exact ++ [{"org_employee_id", employee_id_by_code(prefix, params["code"])}]}

      true ->
        {:ok, exact}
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

  defp page_query(filters, cursor, limit) do
    base =
      from(r in Latest,
        where: r.entity_type == ^@card and not r.deleted,
        order_by: r.record_id,
        limit: ^limit
      )

    base = if cursor, do: from(r in base, where: r.record_id > ^cursor), else: base

    Enum.reduce(filters, base, fn {key, value}, q ->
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

  defp view(card, emp) do
    emp = emp || %{}

    card
    |> Map.delete("entity_type")
    |> Map.put("personnel_number", emp["code"])
    |> Map.put("org_unit_id", emp["org_unit_id"])
    |> Map.put("position_id", emp["position_id"])
    |> Map.put("user_id", emp["user_id"])
  end
end
