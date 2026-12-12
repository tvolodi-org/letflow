defmodule Letflow.Modules.Hr.Signers do
  @moduledoc """
  T-4408 (HR slice H1, build task B5; design `docs/bp/hr/h1-module-shell.md` sections 4.1, 4.4, 5
  and 7; owner decisions D-276 and D-277): the Company signer with a date range.

  One signer period of one company is the record `hr_company_signer` (`legal_entity_id`, `name`,
  `title`, `valid_from`, `valid_to`; an empty `valid_to` means the period is open). The module is
  the Owner of the type, so the writes go through `Letflow.Entities.Records` with the module
  authority. `prefix` comes from the authenticated tenant on the server side only (INV-1); no
  function takes a tenant identifier and no route takes a company id from the path (INV-10).

  `create/3` adds a signer from a date: the new period is written OPEN and the open period it
  replaces is closed the day before, in ONE transaction (A-9: "a change of signer is a change
  from a date"). The periods of one company never overlap: a `valid_from` that is not after the
  start of the open period, or that falls inside a closed period of that company, is refused
  (`:signer_period_overlap`) and nothing is written. `legal_entity_id` must name a live org legal
  company of this tenant (`:legal_entity_not_found`, `:legal_entity_inactive`).

  `signer_on/3` answers the signer of a date (`{:ok, period}`) or none (`{:error, :not_found}`):
  the period whose range covers the date. H2 and H3 print with it. HR does not read the tenant
  settings `signatory_name` / `signatory_title` (`lib/letflow/identity/tenant_settings.ex:40`):
  those are one signer with no date and serve the stock and asset forms (design 4.4).

  The audit chain gets the fact and the changed field NAMES, never the values (design 4.3): the
  signer's name is personal data and stays out of the tenant-wide chain. No masking, encryption,
  reveal action or read log (D-277, postponed). Invented data only (D-261).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @signer "hr_company_signer"
  @company "org_legal_entity"
  @max_text_bytes 200
  @create_keys ~w(legal_entity_id name title valid_from)
  @fields ~w(legal_entity_id name title valid_from valid_to)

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
        |> Enum.map(&to_map/1)
        |> Enum.sort_by(&period_key/1)

      {:ok, %{"items" => items}}
    end
  end

  @doc """
  Adds a signer of one company from a date. `attrs` (string keys): `legal_entity_id`, `name`,
  `title` and `valid_from` (an ISO date) are required. The new period is open; the open period
  of that company is closed the day before, in the same transaction.

  Refusals write nothing: `:legal_entity_not_found` (a company that is not one of this tenant),
  `:legal_entity_inactive` (a retired company), `:signer_period_overlap` (the periods of that
  company would overlap), `{:field_invalid, key}` and `{:field_not_allowed, key}`.
  """
  @spec create(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, opts) when is_binary(prefix) and is_map(opts) do
    with :ok <- check_map(attrs),
         {:ok, company} <- live_company(prefix, Map.get(attrs, "legal_entity_id")),
         :ok <- check_keys(attrs),
         {:ok, from} <- check_date(Map.get(attrs, "valid_from")),
         :ok <- check_text(attrs, "name"),
         :ok <- check_text(attrs, "title") do
      write(prefix, company, attrs, from, opts)
    end
  end

  @doc """
  The signer of one company on one date: `{:ok, period}` or `{:error, :not_found}` (no signer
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

  defp write(prefix, company, attrs, from, opts) do
    actor = Map.get(opts, :actor_id)

    Repo.transaction(fn ->
      with {:ok, periods} <- periods_of(prefix, company),
           :ok <- check_overlap(periods, from),
           {:ok, closed} <- close_open(prefix, periods, from, actor),
           {:ok, id} <- create_period(prefix, company, attrs, from, actor),
           :ok <- audit_created(prefix, actor, id),
           :ok <- audit_closed(prefix, actor, closed),
           {:ok, view} <- read(prefix, id) do
        view
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp create_period(prefix, company, attrs, from, actor) do
    values = %{
      "legal_entity_id" => company,
      "name" => attrs["name"],
      "title" => attrs["title"],
      "valid_from" => Date.to_iso8601(from)
    }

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
          |> Map.drop(["record_id"])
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
  defp audit_created(prefix, actor, signer_id) do
    entry = %{
      actor_id: actor,
      action: "hr_company_signer.created",
      resource_type: @signer,
      resource_id: signer_id,
      before_state: nil,
      after_state: %{"fields" => Enum.sort(@fields)}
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

  # -- checks -----------------------------------------------------------------------------------

  # The periods of one company never overlap: the new period may only start AFTER the start of
  # the open period (the current signer), and never inside a closed period of that company.
  defp check_overlap(periods, from) do
    iso = Date.to_iso8601(from)
    open = Enum.find(periods, &is_nil(&1["valid_to"]))

    cond do
      open && not starts_after?(open, from) ->
        {:error, :signer_period_overlap}

      Enum.any?(periods, &covers?(&1, iso)) ->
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

  defp covers?(period, iso) do
    with starts when is_binary(starts) <- period["valid_from"],
         ends when is_binary(ends) <- period["valid_to"] do
      starts <= iso and ends >= iso
    else
      _ -> false
    end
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
    case Enum.find(Map.keys(attrs), &(&1 not in @create_keys)) do
      nil -> :ok
      key when is_binary(key) -> {:error, {:field_not_allowed, key}}
      _ -> {:error, {:field_invalid, "attrs"}}
    end
  end

  # The byte bound comes first: the value is a request value and no per-character work may run
  # before it (SF-01).
  defp check_text(attrs, key) do
    case Map.get(attrs, key) do
      value when is_binary(value) and byte_size(value) <= @max_text_bytes ->
        if String.trim(value) == "", do: {:error, {:field_invalid, key}}, else: :ok

      _ ->
        {:error, {:field_invalid, key}}
    end
  end

  defp check_date(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, date} -> {:ok, date}
      _ -> {:error, {:field_invalid, "valid_from"}}
    end
  end

  defp check_date(_value), do: {:error, {:field_invalid, "valid_from"}}

  # -- read -------------------------------------------------------------------------------------

  defp read(prefix, id) do
    case ReadApi.lookup(prefix, id, [@signer]) do
      {:ok, period} -> {:ok, Map.delete(period, "entity_type")}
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
