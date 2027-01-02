defmodule Letflow.Modules.Hr.Signers do
  @moduledoc """
  T-4408 (HR slice H1, build task B5; design `docs/bp/hr/h1-module-shell.md` sections 4.1, 4.4, 5
  and 7; owner decisions D-276 and D-277): the Company signer with a date range.

  One signer period of one company is the record `hr_company_signer` (`legal_entity_id`, `name`,
  `title`, `valid_from`, `valid_to`; an empty `valid_to` means the period is open). The module is
  the Owner of the type, so the writes go through `Letflow.Entities.Records` with the module
  authority. `prefix` comes from the authenticated tenant on the server side only (INV-1); no
  function takes a tenant identifier and no route takes a company id from the path (INV-10).

  `create/3` adds a signer from a date: the new period is written OPEN and the open main period it
  replaces is closed the day before, in ONE transaction (A-9: "a change of signer is a change
  from a date"). The MAIN periods of one company never overlap: a `valid_from` that is not after the
  start of the open period, or that falls inside a closed period of that company, is refused
  (`:signer_period_overlap`) and nothing is written. `legal_entity_id` must name a live org legal
  company of this tenant (`:legal_entity_not_found`, `:legal_entity_inactive`).

  T-5366 (design T-5361 part a, screen 1): a period is one person's right to sign. It also holds
  the employee card (`employee_id`), the position in Kazakh (`title_kk`; `title` is the Russian
  one), the basis (`charter` or `power_of_attorney`, with number and date), the preambles typed by
  a person and `main`. Only the MAIN periods never overlap and close each other (a period with no
  `main` value is a main one); other signers may overlap and may start on the same day (a director
  and two deputies from 1 January). Refused as `:signer_start_taken`: the same PERSON (the employee
  card, or the printed name when none is linked) twice from one day, and two main signers from one
  day. No database constraint carries this rule (tenant migration 20261229000001 drops the old
  one); an advisory lock per company serialises the check and the write.

  `signer_on/3` answers the signer of a date (`{:ok, period}`) or none (`{:error, :not_found}`):
  the period whose range covers the date. H2 and H3 print with it. HR does not read the tenant
  settings `signatory_name` / `signatory_title` (`lib/letflow/identity/tenant_settings.ex:40`):
  those are one signer with no date and serve the stock and asset forms (design 4.4).

  `update/4` (REQ-948, T-5311) changes a period: the name and the title of the signer and the end
  of the period (`valid_to`; a date ends the period, an empty value opens it again). The company of
  a period and the start of it never change (a body that carries another key is refused), and the
  MAIN periods of one company never overlap (one open main period at a time).

  A period that an order of the company names is NOT changed (`:signer_period_in_use`): the name
  and the title of a period that covers the `order_date` of an order of the company in the state
  `approved`, `printed` or `closed` are not corrected, and a change that would change the signer of
  such a date is refused. The state is the guard, not the print: an order in the state `approved`
  can be on paper already (the director's print leaves the state as it is), so the name and the
  title of a period that covers it are not corrected either. A printed order is a snapshot (the PM
  of 23 Dec 2026): a correction or a close never rewrites an order already printed.

  The four open points of the entry (the owner's questions) are marked to be confirmed by the
  process owner; the build applies the interim defaults of REQ-948 criterion 9.

  The audit chain gets the fact and the changed field NAMES, never the values (design 4.3): the
  signer's name is personal data and stays out of the tenant-wide chain. No masking, encryption,
  reveal action or read log (D-277, postponed). Invented data only (D-261).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ImportRow
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @signer "hr_company_signer"
  @company "org_legal_entity"
  @order "hr_order"
  @card "hr_employee_card"
  @employee "org_employee"
  @unit "org_unit"
  @max_text_bytes 200
  @card_type "hr_employee_card"
  @optional_texts ~w(title_kk basis_number)
  @preambles ~w(preamble_kk preamble_ru)
  @max_preamble_bytes 2000
  @extra_keys ~w(employee_id basis basis_date main) ++ @optional_texts ++ @preambles
  @create_keys ~w(legal_entity_id name title valid_from valid_to) ++ @extra_keys
  @fields ~w(legal_entity_id name title valid_from valid_to)
  @update_keys ~w(name title valid_to) ++ @extra_keys
  # The states of an order that block a change of a period: the order is approved (it can be on
  # paper already), printed or closed (the PM of 23 Dec 2026; the states of the order are
  # `Letflow.Modules.Hr.Orders`).
  @blocking_states ~w(approved printed closed)

  @doc """
  The signer periods of the tenant, or of one company when `params` carries `legal_entity_id`.
  Answer: `{:ok, %{"items" => [period, ...]}}`, the periods of a company in date order.
  """
  @spec list(String.t(), map()) :: {:ok, map()} | {:error, :invalid_filter}
  def list(prefix, params) when is_binary(prefix) and is_map(params) do
    with {:ok, company} <- company_filter(params) do
      query =
        from(r in Latest,
          where: r.entity_type == ^@signer and not r.deleted,
          order_by: r.record_id
        )

      query =
        case company do
          nil ->
            query

          id ->
            from(r in query, where: fragment("?->>'legal_entity_id' = ?", r.field_values, ^id))
        end

      items =
        query
        |> Repo.all(prefix: prefix)
        |> Enum.map(&view/1)
        |> Enum.sort_by(&period_key/1)

      {:ok, %{"items" => items}}
    end
  end

  @doc """
  Adds a signer of one company from a date. `attrs` (string keys): `legal_entity_id`, `name`,
  `title` and `valid_from` (an ISO date) are required. The new period is open; for a main period the open main period
  of that company is closed the day before, in the same transaction.

  Refusals write nothing: `:legal_entity_not_found` (a company that is not one of this tenant),
  `:legal_entity_inactive` (a retired company), `:signer_period_overlap` (the main periods of that
  company would overlap), `{:field_invalid, key}` and `{:field_not_allowed, key}`.
  """
  @spec create(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, opts) when is_binary(prefix) and is_map(opts) do
    with :ok <- check_map(attrs),
         {:ok, company} <- live_company(prefix, Map.get(attrs, "legal_entity_id")),
         :ok <- check_keys(attrs),
         {:ok, from} <- check_date(Map.get(attrs, "valid_from")),
         :ok <- check_text(attrs, "name"),
         :ok <- check_text(attrs, "title"),
         {:ok, to} <- check_optional_to(attrs),
         :ok <- check_valid_to_after(%{"valid_from" => Date.to_iso8601(from)}, to),
         {:ok, extra} <- check_extra(prefix, attrs) do
      extra = Map.put_new(extra, "main", true)
      write(prefix, company, attrs, from, {to, extra}, opts)
    end
  end

  @doc """
  Changes a period of the company of the caller. `attrs` (string keys) carries the `name` and the
  `title` of the signer and the `valid_to` of the period: a date ends the period, an empty value
  opens it again. The company and the start of a period never change, so a body that carries
  `legal_entity_id`, `valid_from`, `record_id` or any other key is refused.

  The main periods of one company never overlap and the company keeps one open main period at a time
  (`:signer_period_overlap`).

  A period that an order of the company names is not changed (`:signer_period_in_use`): the name
  and the title of a period that covers the `order_date` of an order of the company in the state
  `approved`, `printed` or `closed` are not corrected, and a change that would change the signer of
  such a date is refused.

  Refusals write nothing: `:not_found` (an id that is not a period of this tenant),
  `{:field_invalid, key}`, `{:field_not_allowed, key}`, `:signer_period_overlap` and
  `:signer_period_in_use`.
  """
  @spec update(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def update(prefix, id, attrs, opts) when is_binary(prefix) and is_map(opts) do
    with :ok <- check_map(attrs),
         {:ok, period} <- read(prefix, id),
         :ok <- check_update_keys(attrs),
         {:ok, name} <- text_value(attrs, "name"),
         {:ok, title} <- text_value(attrs, "title"),
         {:ok, valid_to} <- check_valid_to(attrs),
         :ok <- check_valid_to_after(period, valid_to),
         {:ok, extra} <- check_extra(prefix, attrs) do
      write_change(prefix, period, {name, title, valid_to, extra}, opts)
    end
  end

  @doc "The period `id` of this tenant, or `{:error, :not_found}` (INV-5)."
  @spec get(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def get(prefix, id), do: read(prefix, id)

  @doc false
  # The view of a period row: a period that holds no `main` value is a main one.
  def view(row), do: row |> to_map() |> Map.put_new("main", true)

  @doc """
  The MAIN signer of one company on one date: `{:ok, period}` or `{:error, :not_found}` (no signer
  for that date, or a company that is not one of this tenant). A date that is not a date is
  `{:error, {:field_invalid, "date"}}`. `date` is a `Date` or an ISO date string. H2 and H3 print
  with it (design 4.4).
  """
  @spec signer_on(String.t(), term(), term()) :: {:ok, map()} | {:error, term()}
  def signer_on(prefix, legal_entity_id, date) when is_binary(prefix) do
    with {:ok, company} <- cast_uuid(legal_entity_id),
         {:ok, day} <- to_date(date) do
      find_period(prefix, company, Date.to_iso8601(day))
    else
      :error -> {:error, :not_found}
      {:error, _} = error -> error
    end
  end

  # -- write ------------------------------------------------------------------------------------

  # The change of a period: the name, the title and the end of it change, the company and the
  # start of it do not. One record version of the period and one audit line.
  defp write_change(prefix, period, {name, title, valid_to, extra}, opts) do
    actor = Map.get(opts, :actor_id)
    company = period["legal_entity_id"]
    changed = changed_period(period, name, title, valid_to, extra)
    fields = changed_fields(period, changed)

    Repo.transaction(fn ->
      with :ok <- lock_company(prefix, company),
           {:ok, periods} <- periods_of(prefix, company),
           :ok <- check_change_overlap(periods, changed),
           :ok <- check_start(periods, changed),
           :ok <- check_in_use(prefix, periods, period, changed, valid_to),
           {:ok, id} <- change_period(prefix, changed, actor),
           :ok <- audit_updated(prefix, actor, id, fields),
           {:ok, view} <- read(prefix, id) do
        view
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # The write of the change: the values of the changed period. Its own writer (the close of the
  # open period is a different act with its own audit line), so it carries its own idempotency key.
  defp change_period(prefix, period, actor) do
    values = Map.drop(period, ["record_id", "entity_type"])

    attrs = %{
      entity_type: @signer,
      record_id: period["record_id"],
      field_values: values,
      actor_id: actor,
      idempotency_key: "hr-signer-change:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.update_record(attrs, prefix, owner()) do
      {:ok, _} -> {:ok, period["record_id"]}
      {:error, _} = error -> error
    end
  end

  # An open period carries no end at all: the key is absent, the shape of the period of today.
  defp put_valid_to(values, nil), do: Map.delete(values, "valid_to")
  defp put_valid_to(values, valid_to), do: Map.put(values, "valid_to", Date.to_iso8601(valid_to))

  # The end of a period as the periods carry it: an ISO date, and nothing at all for an open
  # period. Every comparison of two ends of periods is done in this one form.
  defp iso_end(nil), do: nil
  defp iso_end(valid_to), do: Date.to_iso8601(valid_to)

  defp write(prefix, company, attrs, from, {to, extra}, opts) do
    actor = Map.get(opts, :actor_id)
    main? = extra["main"]

    Repo.transaction(fn ->
      with :ok <- lock_company(prefix, company),
           {:ok, periods} <- periods_of(prefix, company),
           mains = if(main?, do: Enum.filter(periods, &main?/1), else: []),
           :ok <- check_overlap(mains, from, to),
           :ok <-
             check_start(periods, %{
               "valid_from" => Date.to_iso8601(from),
               "employee_id" => extra["employee_id"],
               "name" => attrs["name"],
               "main" => main?
             }),
           {:ok, closed} <- close_open(prefix, mains, from, actor),
           {:ok, id} <- create_period(prefix, company, attrs, from, {to, extra}, actor),
           :ok <- audit_created(prefix, actor, id, extra),
           :ok <- audit_closed(prefix, actor, closed),
           {:ok, view} <- read(prefix, id) do
        view
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp create_period(prefix, company, attrs, from, {to, extra}, actor) do
    values =
      %{
        "legal_entity_id" => company,
        "name" => attrs["name"],
        "title" => attrs["title"],
        "valid_from" => Date.to_iso8601(from)
      }
      |> put_valid_to(to)
      |> Map.merge(extra)
      |> clean()

    entry = %{
      entity_type: @signer,
      field_values: values,
      actor_id: actor,
      idempotency_key: "hr-signer:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.create_record(entry, prefix, owner()) do
      {:ok, %{record: record}} -> {:ok, record.record_id}
      {:error, _} = error -> error
    end
  end

  # A-9: a change of signer is a change from a date. The open period ends the day before the
  # new one starts; the write is one record version of that period.
  defp close_open(prefix, periods, from, actor) do
    case Enum.find(periods, &is_nil(&1["valid_to"])) do
      nil ->
        {:ok, nil}

      open ->
        values =
          open
          |> Map.drop(["record_id", "entity_type"])
          |> Map.put("valid_to", Date.to_iso8601(Date.add(from, -1)))

        update_period(prefix, open["record_id"], values, actor)
    end
  end

  defp update_period(prefix, id, values, actor) do
    attrs = %{
      entity_type: @signer,
      record_id: id,
      field_values: values,
      actor_id: actor,
      idempotency_key: "hr-signer-close:" <> Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.update_record(attrs, prefix, owner()) do
      {:ok, _} -> {:ok, id}
      {:error, _} = error -> error
    end
  end

  # INV-8: Audit raises on a database failure; the rescue turns it into a refusal. The line
  # names the fields and never their values: the signer's name is personal data and stays out of
  # the tenant-wide audit chain (design 4.3, controls.md section 5).
  defp audit_created(prefix, actor, signer_id, extra) do
    present = for {key, value} <- extra, key != "main", value not in [nil, ""], do: key

    entry = %{
      actor_id: actor,
      action: "hr_company_signer.created",
      resource_type: @signer,
      resource_id: signer_id,
      before_state: nil,
      after_state: %{"fields" => Enum.sort(@fields ++ present)}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # The line of the period that was closed: the fact and the field name, never the dates.
  defp audit_closed(_prefix, _actor, nil), do: :ok

  defp audit_closed(prefix, actor, signer_id) do
    entry = %{
      actor_id: actor,
      action: "hr_company_signer.closed",
      resource_type: @signer,
      resource_id: signer_id,
      before_state: nil,
      after_state: %{"fields" => ["valid_to"]}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # The line of the change: the fact and the NAMES of the fields that changed, never their values
  # (the name of the signer is personal data and stays out of the tenant-wide audit chain).
  defp audit_updated(prefix, actor, signer_id, fields) do
    entry = %{
      actor_id: actor,
      action: "hr_company_signer.updated",
      resource_type: @signer,
      resource_id: signer_id,
      before_state: nil,
      after_state: %{"fields" => fields}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # -- the change of a period ----------------------------------------------------------------------

  # Only the name, the title and the end of the period change: the company and the start of a
  # period never change.
  defp check_update_keys(attrs) do
    case Enum.find(
           Map.keys(attrs),
           &(&1 not in @update_keys and not ImportRow.extension_key?(&1))
         ) do
      nil -> :ok
      key when is_binary(key) -> {:error, {:field_not_allowed, key}}
      _ -> {:error, {:field_invalid, "attrs"}}
    end
  end

  # The end of the period: a date ends it, an empty value opens it again. Anything else is a bad
  # field, and the byte bound comes before any per-character work (SF-01).
  defp check_valid_to(attrs) do
    case Map.get(attrs, "valid_to") do
      value when is_binary(value) and byte_size(value) <= 10 ->
        if String.trim(value) == "" do
          {:ok, nil}
        else
          case Date.from_iso8601(value) do
            {:ok, date} -> {:ok, date}
            _ -> {:error, {:field_invalid, "valid_to"}}
          end
        end

      _ ->
        {:error, {:field_invalid, "valid_to"}}
    end
  end

  # The end of a period is not before the start of it.
  defp check_valid_to_after(_period, nil), do: :ok

  defp check_valid_to_after(period, valid_to) do
    case date(period["valid_from"]) do
      nil ->
        :ok

      starts ->
        if Date.compare(valid_to, starts) == :lt,
          do: {:error, {:field_invalid, "valid_to"}},
          else: :ok
    end
  end

  # The names of the fields that changed, never their values.
  defp changed_fields(period, changed) do
    (~w(name title valid_to) ++ @extra_keys)
    |> Enum.filter(&(field(period, &1) != field(changed, &1)))
    |> Enum.sort()
  end

  defp field(period, "main"), do: main?(period)
  defp field(period, key), do: period[key]

  # The main periods of one company never overlap, and the company keeps one open main period at a
  # time: the new range of a main period may not share a day with another main one.
  defp check_change_overlap(periods, changed) do
    others = Enum.reject(periods, &(&1["record_id"] == changed["record_id"]))

    if main?(changed) and
         Enum.any?(others, &(main?(&1) and overlaps?(range(changed), range(&1)))) do
      {:error, :signer_period_overlap}
    else
      :ok
    end
  end

  defp main?(period), do: period["main"] != false

  # One person starts once on one day, and one main signer starts on one day. `period` is the new
  # or the changed period; its own row is no rival.
  defp check_start(periods, period) do
    taken? =
      Enum.any?(periods, fn other ->
        other["record_id"] != period["record_id"] and
          other["valid_from"] == period["valid_from"] and
          (person(other) == person(period) or (main?(other) and main?(period)))
      end)

    if taken?, do: {:error, :signer_start_taken}, else: :ok
  end

  # The person of a period: the employee card, else the printed name.
  defp person(%{"employee_id" => id}) when is_binary(id) and id != "", do: {:card, id}

  defp person(period),
    do: {:name, period["name"] |> to_string() |> String.trim() |> String.downcase()}

  # Held until the transaction ends: the check and the write of one company do not interleave.
  defp lock_company(prefix, company) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", [prefix <> ":signer:" <> company])
    :ok
  end

  # The range of a period: its start and its end; an open period has no end and reaches every
  # later day.
  defp range(period), do: {period["valid_from"], period["valid_to"]}

  # Two ranges share a day when the start of one is not after the end of the other.
  defp overlaps?({from_a, to_a}, {from_b, to_b}) do
    reaches?(from_a, to_b) and reaches?(from_b, to_a)
  end

  defp reaches?(_from, nil), do: true
  defp reaches?(from, to), do: from <= to

  # The last day the change can reach: the open period reaches every later day, a period that is
  # open again reaches every later day. BOTH ends are ISO dates (`YYYY-MM-DD`), so the later of
  # the two is the later of the two strings (the ISO form sorts as the dates do). A `%Date{}` and
  # a string are NOT comparable: a map sorts below a binary, so the bound would always be the old
  # end and an extended period would reach no order.
  defp upper_bound(nil, _new), do: nil
  defp upper_bound(_old, nil), do: nil

  defp upper_bound(old, new) when is_binary(old) and is_binary(new) do
    if(new > old, do: new, else: old)
  end

  # An end that is not an ISO date (a stored value this module never writes) must not hide an
  # order: the search then reaches every later day.
  defp upper_bound(_old, _new), do: nil

  # A period that an order of the company names is not changed. The guard is by STATE: the orders
  # in the state approved, printed or closed block the change, the others do not (a draft can be
  # deleted, an executed order has no number yet and a cancelled order can never be printed).
  defp check_in_use(prefix, periods, period, changed, valid_to) do
    company = period["legal_entity_id"]
    orders = blocking_orders(prefix, company, period, valid_to)

    if orders == [] do
      :ok
    else
      after_periods = Enum.map(periods, &replace_period(&1, changed))

      renamed? =
        main?(period) and
          (changed["name"] != period["name"] or changed["title"] != period["title"])

      Enum.find_value(orders, :ok, fn order ->
        date = order["order_date"]

        cond do
          # the change would change the signer of the date of the order
          signer_of(periods, date) != signer_of(after_periods, date) ->
            {:error, :signer_period_in_use}

          # the name or the title of a period that covers the date of the order would change
          renamed? and covers_date?(period, date) ->
            {:error, :signer_period_in_use}

          true ->
            false
        end
      end)
    end
  end

  # The orders of the company that block a change: the ones in a blocking state whose date the
  # change can reach (the start of the period never changes, so a date before it is untouched).
  defp blocking_orders(prefix, company, period, valid_to) do
    from_iso = period["valid_from"]
    upper = upper_bound(period["valid_to"], iso_end(valid_to))

    query =
      from(r in Latest,
        where:
          r.entity_type == ^@order and not r.deleted and
            fragment("?->>'state' = ANY(?)", r.field_values, ^@blocking_states) and
            fragment("?->>'order_date' >= ?", r.field_values, ^from_iso)
      )

    query =
      if upper do
        from(r in query, where: fragment("?->>'order_date' <= ?", r.field_values, ^upper))
      else
        query
      end

    orders =
      query
      |> Repo.all(prefix: prefix)
      |> Enum.map(&to_map/1)

    companies = order_companies(prefix, orders)

    Enum.zip(orders, companies)
    |> Enum.filter(fn {_order, order_company} -> order_company == company end)
    |> Enum.map(fn {order, _company} -> order end)
  end

  # The company of every order: the legal entity of the unit of its first employee that has one
  # (the way the print finds it, `Letflow.Modules.Hr.OrderPrint`).
  defp order_companies(prefix, orders) do
    card_ids = orders |> Enum.flat_map(&order_card_ids/1) |> Enum.uniq()
    cards = records_of(prefix, @card, card_ids)

    employee_ids =
      cards |> Map.values() |> Enum.map(&Map.get(&1, "org_employee_id")) |> Enum.uniq()

    employees = records_of(prefix, @employee, employee_ids)
    unit_ids = employees |> Map.values() |> Enum.map(&Map.get(&1, "org_unit_id")) |> Enum.uniq()
    units = records_of(prefix, @unit, unit_ids)

    Enum.map(orders, &order_company(&1, cards, employees, units))
  end

  defp order_company(order, cards, employees, units) do
    order
    |> order_card_ids()
    |> Enum.find_value(nil, fn card_id ->
      with %{"org_employee_id" => employee_id} <- Map.get(cards, card_id),
           %{"org_unit_id" => unit_id} <- Map.get(employees, employee_id),
           %{"legal_entity_id" => company} <- Map.get(units, unit_id) do
        company
      else
        _ -> nil
      end
    end)
  end

  # The cards of an order: the employees of the order are cards of this tenant.
  defp order_card_ids(order) do
    order
    |> Map.get("employees")
    |> List.wrap()
    |> Enum.filter(&is_binary/1)
  end

  # The records of the type with those ids: the record id and its field values.
  defp records_of(prefix, type, ids) when is_list(ids) do
    if ids == [] do
      %{}
    else
      Repo.all(
        from(r in Latest,
          where: r.entity_type == ^type and not r.deleted and r.record_id in ^ids
        ),
        prefix: prefix
      )
      |> Map.new(fn row -> {row.record_id, row.field_values} end)
    end
  end

  # The period that covers the date, or none: the same rule as the read of a date
  # (`signer_on/3`), on the periods of the company.
  defp signer_of(periods, iso) when is_binary(iso) do
    periods
    |> Enum.filter(fn period ->
      main?(period) and is_binary(period["valid_from"]) and period["valid_from"] <= iso
    end)
    |> Enum.reduce(nil, fn period, best ->
      case best do
        nil -> period
        _ -> if period["valid_from"] > best["valid_from"], do: period, else: best
      end
    end)
    |> case do
      nil -> nil
      period -> if covers_date?(period, iso), do: period["record_id"], else: nil
    end
  end

  defp signer_of(_periods, _iso), do: nil

  # The period covers the date: it starts on it or before it and it ends on it or after it (an
  # open period ends never).
  defp covers_date?(period, iso) do
    starts = period["valid_from"]
    ends = period["valid_to"]

    is_binary(starts) and starts <= iso and (is_nil(ends) or (is_binary(ends) and ends >= iso))
  end

  defp changed_period(period, name, title, valid_to, extra) do
    period
    |> Map.put("name", name)
    |> Map.put("title", title)
    |> put_valid_to(valid_to)
    |> Map.merge(extra)
    |> clean()
  end

  # An empty value is no value; the number and the date of the basis belong to a power of attorney.
  defp clean(values) do
    values = Map.reject(values, fn {_, v} -> v in [nil, ""] end)

    if values["basis"] == "power_of_attorney",
      do: values,
      else: Map.drop(values, ~w(basis_number basis_date))
  end

  defp replace_period(period, changed) do
    if period["record_id"] == changed["record_id"], do: changed, else: period
  end

  # -- checks -----------------------------------------------------------------------------------

  # The main periods of one company never overlap: a new main period may only start AFTER the
  # start of the open main one (which it closes), and never share a day with a closed one. `mains`
  # is empty for a signer who is not the main one.
  defp check_overlap(mains, from, to) do
    open = Enum.find(mains, &is_nil(&1["valid_to"]))
    new = {Date.to_iso8601(from), iso_end(to)}

    cond do
      open && not starts_after?(open, from) ->
        {:error, :signer_period_overlap}

      Enum.any?(mains, &(is_binary(&1["valid_to"]) and overlaps?(new, range(&1)))) ->
        {:error, :signer_period_overlap}

      true ->
        :ok
    end
  end

  # The open period must start before the new one. A stored date that is not an ISO date is no
  # date a caller may rely on: the period is treated as starting before (the refusal is the
  # safe answer).
  defp starts_after?(period, from) do
    case date(period["valid_from"]) do
      nil -> false
      starts -> Date.compare(from, starts) == :gt
    end
  end

  # The period of `company` that starts on `from` or before it. The dates are ISO strings, so
  # they compare as text (the same order as the calendar).
  defp periods_of(prefix, company) do
    rows =
      Repo.all(
        from(r in Latest,
          where:
            r.entity_type == ^@signer and not r.deleted and
              fragment("?->>'legal_entity_id' = ?", r.field_values, ^company)
        ),
        prefix: prefix
      )

    {:ok, Enum.map(rows, &to_map/1)}
  end

  # A stored date that is not an ISO date is no period of this company that a caller may rely on.
  defp date(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> date
      _ -> nil
    end
  end

  defp date(_value), do: nil

  # The company of the body: a live org legal company of this tenant. A missing or malformed id
  # is a bad body (422); an id that names no company of this tenant is the same 404 as an unknown
  # one (INV-5).
  defp live_company(_prefix, nil), do: {:error, {:field_invalid, "legal_entity_id"}}

  defp live_company(prefix, id) do
    case cast_uuid(id) do
      {:ok, company} ->
        case ReadApi.lookup(prefix, company, [@company]) do
          {:ok, %{"active" => true}} -> {:ok, company}
          {:ok, _retired} -> {:error, :legal_entity_inactive}
          _ -> {:error, :legal_entity_not_found}
        end

      :error ->
        {:error, {:field_invalid, "legal_entity_id"}}
    end
  end

  defp check_map(attrs) when is_map(attrs), do: :ok
  defp check_map(_attrs), do: {:error, {:field_invalid, "attrs"}}

  defp check_keys(attrs) do
    case Enum.find(
           Map.keys(attrs),
           &(&1 not in @create_keys and not ImportRow.extension_key?(&1))
         ) do
      nil -> :ok
      key when is_binary(key) -> {:error, {:field_not_allowed, key}}
      _ -> {:error, {:field_invalid, "attrs"}}
    end
  end

  # The byte bound comes first: the value is a request value and no per-character work may run
  # before it (SF-01).
  defp check_text(attrs, key) do
    case text_value(attrs, key) do
      {:ok, _value} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  # The text of a field and its value: not empty and not longer than the bound.
  defp text_value(attrs, key) do
    case Map.get(attrs, key) do
      value when is_binary(value) and byte_size(value) <= @max_text_bytes ->
        if String.trim(value) == "", do: {:error, {:field_invalid, key}}, else: {:ok, value}

      _ ->
        {:error, {:field_invalid, key}}
    end
  end

  # The end of a new period: none at all (absent or empty), or a day.
  defp check_optional_to(attrs) do
    case Map.get(attrs, "valid_to") do
      nil -> {:ok, nil}
      _ -> check_valid_to(attrs)
    end
  end

  # The other fields of a period (T-5366): only the keys the body carries; an empty value clears
  # the field. Byte bounds come before any work on a text (SF-01).
  defp check_extra(prefix, attrs) do
    Enum.reduce_while(Map.take(attrs, @extra_keys), {:ok, %{}}, fn {key, value}, {:ok, acc} ->
      case check_field(prefix, key, value) do
        :ok -> {:cont, {:ok, Map.put(acc, key, value)}}
        :error -> {:halt, {:error, {:field_invalid, key}}}
      end
    end)
  end

  defp check_field(_prefix, "main", value), do: if(is_boolean(value), do: :ok, else: :error)
  defp check_field(_prefix, _key, value) when value in [nil, ""], do: :ok

  defp check_field(prefix, "employee_id", value) do
    with {:ok, id} <- cast_uuid(value),
         {:ok, _} <- ReadApi.lookup(prefix, id, [@card_type]) do
      :ok
    else
      _ -> :error
    end
  end

  defp check_field(_prefix, "basis", value),
    do: if(value in ["charter", "power_of_attorney"], do: :ok, else: :error)

  defp check_field(_prefix, "basis_date", value) do
    with true <- is_binary(value) and byte_size(value) <= 10,
         {:ok, _} <- Date.from_iso8601(value) do
      :ok
    else
      _ -> :error
    end
  end

  defp check_field(_prefix, key, value) do
    bound = if key in @preambles, do: @max_preamble_bytes, else: @max_text_bytes

    if is_binary(value) and byte_size(value) <= bound and String.valid?(value) and
         not String.contains?(value, <<0>>),
       do: :ok,
       else: :error
  end

  defp check_date(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, {:field_invalid, "valid_from"}}
    end
  end

  defp check_date(_value), do: {:error, {:field_invalid, "valid_from"}}

  # -- read -------------------------------------------------------------------------------------

  # The period of this tenant. The id goes through the cast of the module first, so an id that is
  # not a uuid is the same 404 as an unknown one (INV-5), never a raise.
  defp read(prefix, id) do
    with {:ok, id} <- cast_uuid(id),
         {:ok, period} <- ReadApi.lookup(prefix, id, [@signer]) do
      {:ok, period |> Map.delete("entity_type") |> Map.put_new("main", true)}
    else
      _ -> {:error, :not_found}
    end
  end

  # The period that starts on the date or before it; it covers the date while it is open or
  # until its end.
  defp find_period(prefix, company, iso) do
    row =
      Repo.one(
        from(r in Latest,
          where:
            r.entity_type == ^@signer and not r.deleted and
              fragment("?->>'legal_entity_id' = ?", r.field_values, ^company) and
              fragment("coalesce(?->>'main', 'true') <> 'false'", r.field_values) and
              fragment("?->>'valid_from' <= ?", r.field_values, ^iso),
          order_by: [desc: fragment("?->>'valid_from'", r.field_values)],
          limit: 1
        ),
        prefix: prefix
      )

    case row do
      nil -> {:error, :not_found}
      row -> covering(to_map(row), iso)
    end
  end

  defp covering(period, iso) do
    valid_to = period["valid_to"]

    if is_nil(valid_to) or (is_binary(valid_to) and valid_to >= iso),
      do: {:ok, period},
      else: {:error, :not_found}
  end

  defp company_filter(params) do
    case Map.get(params, "legal_entity_id") do
      nil ->
        {:ok, nil}

      value when is_binary(value) ->
        case Ecto.UUID.cast(value) do
          {:ok, id} -> {:ok, id}
          :error -> {:error, :invalid_filter}
        end

      _ ->
        {:error, :invalid_filter}
    end
  end

  defp cast_uuid(value) when is_binary(value) do
    case Ecto.UUID.cast(value) do
      {:ok, id} -> {:ok, id}
      :error -> :error
    end
  end

  defp cast_uuid(_value), do: :error

  defp to_date(%Date{} = date), do: {:ok, date}

  defp to_date(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, {:field_invalid, "date"}}
    end
  end

  defp to_date(_value), do: {:error, {:field_invalid, "date"}}

  # The fields of the period and its record id, without the type: the same shape the card and
  # the order answers carry (`cards.ex` view/2, `orders.ex` list/4).
  defp to_map(%Latest{} = row), do: Map.put(row.field_values, "record_id", row.record_id)

  # The periods of a company in date order.
  defp period_key(period), do: {period["legal_entity_id"], period["valid_from"]}

  defp owner, do: ManagedTypes.owner_for!(Hr)
end
