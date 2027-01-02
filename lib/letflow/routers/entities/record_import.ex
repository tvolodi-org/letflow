defmodule Letflow.Routers.Entities.RecordImport do
  @moduledoc """
  Record import handler (POST /entities/records/:entity_type/import, REQ-320).

  Extracted from `Letflow.Routers.Entities` (GH #2833). The route table stays there;
  each route's handler delegates here with the arguments it had as a local function,
  so behaviour, the INV-1 prefix handling and every response are unchanged.
  """

  require Logger

  alias Letflow.Api.Authorization
  alias Letflow.Api.Error
  alias Letflow.Api.Response
  alias Letflow.Api.ScopeGate
  alias Letflow.Entities.CsvImport
  alias Letflow.Entities.Definitions
  alias Letflow.Entities.ImportAccess
  alias Letflow.Entities.ImportUpsert
  alias Letflow.Entities.ManagedImport
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Modules.Catalog
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.RecordAccess
  alias Letflow.Entities.ReferenceCheck
  alias Letflow.Entities.Records
  alias Letflow.Entities.ScopedLookup
  alias Letflow.Entities.ScopedWrites
  alias Letflow.Entities.XlsxImport

  import Letflow.Routers.Entities.Support

  # ══ POST /entities/records/:entity_type/import (REQ-320) ═════════════
  #
  # Design doc: req314-entity-record-bulk-export-import.md §3 (write path
  # and per-batch failure semantics), §4 (route shape), §6/INV-5 (tenant
  # scoping, not-found folding), §7 (the 200-record cap and its 413).
  #
  # ⛔ Check ordering is load-bearing, not cosmetic (§7's own "cheapest,
  # most structural check first" discipline):
  #
  #   1. the 200-record cap (§7) -- before entity-type/definition resolution
  #      or ANY per-entry validation, never a silent truncation;
  #   2. the `record_export_schema_version` gate (§1/§3) -- before tenant
  #      resolution or any database touch, a distinct 422 from a generic
  #      validation failure;
  #   3. the `entity_type` path-vs-body match (§4) -- before any
  #      `create_record/2` call.
  #
  #   4. (GH #2659) the optional `upsert_by` member: absent -> the create-only
  #      import above, byte-identical to before; "external_ref" -> the
  #      idempotent upsert (`Letflow.Entities.ImportUpsert`); other -> 422.
  #
  # Only after checks 1-3 pass does the body reach an entry. Check 4 only selects
  # the mode: absent -> `create_record/2` per entry, "external_ref" -> the upsert.
  @record_export_schema_version "entities/record-export/v1"
  @import_record_cap 200

  @csv_refusal_details %{
    csv_invalid_utf8: "csv file is not valid UTF-8",
    csv_header_missing: "csv file has no header row",
    csv_malformed: "csv file is malformed",
    csv_duplicate_header: "csv header has a duplicate column",
    csv_unknown_header: "csv header has a column that is not a field of the entity type",
    csv_external_ref_pair: "external_ref_system and external_ref_id must be given together"
  }
  @csv_refusals Map.keys(@csv_refusal_details)

  @xlsx_media_type "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
  @xlsx_refusal_details %{
    xlsx_unreadable: "xlsx file is not readable",
    xlsx_too_large: "xlsx file is too large when uncompressed",
    xlsx_header_missing: "xlsx file has no header row",
    xlsx_duplicate_header: "xlsx header has a duplicate column",
    xlsx_unknown_header: "xlsx header has a column that is not a field of the entity type",
    xlsx_external_ref_pair: "external_ref_system and external_ref_id must be given together"
  }
  @xlsx_refusals Map.keys(@xlsx_refusal_details)

  @doc false
  def handle_import_records(conn, entity_type) do
    restricted? = import_type_restricted?(conn.assigns.auth_context)
    {conn, scope} = import_scope(conn, entity_type)

    case RecordAccess.write(conn.assigns.auth_context.user_id, entity_type, prefix!(conn)) do
      :managed -> managed_import(conn, entity_type, scope)
      :write_denied -> Response.forbidden(conn, "insufficient permissions")
      # decision 0081 D4 / roles stage 0 S0-1: a caller who holds Import without
      # EntitiesRecordsImportAnyType imports module-managed types with a registered import
      # function and nothing else.
      _access when restricted? -> Response.forbidden(conn, "insufficient permissions")
      access -> import_records_with_access(conn, entity_type, access, scope, nil)
    end
  end

  # D-093 / decision 0081 D4: STOREKEEPER's import covers `stock_opening_line` only. The set of every
  # other type is computed for the wide permission, so the tenant-wide grant of a role without it
  # (STOREKEEPER) never widens another role's scoped import through the union (0081 D4 ruling).
  defp import_scope(conn, "stock_opening_line"),
    do: ScopeGate.scope_set(conn, :EntitiesRecordsImport)

  defp import_scope(conn, _entity_type),
    do: ScopeGate.scope_set(conn, :EntitiesRecordsImportAnyType)

  # Roles stage 0 S0-1: holds Import but not the wide permission (today: STOREKEEPER without
  # TENANT_ADMIN/PLATFORM_ADMIN).
  defp import_type_restricted?(auth_context) do
    roles = Authorization.roles_from_strings(Map.get(auth_context, :roles, []))

    Authorization.has_permission?(roles, :EntitiesRecordsImport) and
      not Authorization.has_permission?(roles, :EntitiesRecordsImportAnyType)
  end

  # REQ-651 (decision 0077 D5): a managed type imports only when its owning module registered an
  # import function for it; otherwise the answer is the 403 it always was (nothing was read).
  # `write/3` answers `:managed` only for a type visible to the caller, so this branch reveals
  # nothing the 403 did not.
  defp managed_import(conn, entity_type, scope) do
    prefix = prefix!(conn)

    with {:ok, module_id} <- ManagedTypes.owner_of(entity_type, prefix),
         :ok <- managed_import_allowed(conn, module_id, entity_type),
         :ok <- Catalog.import_function(module_id, entity_type) do
      access = RecordAccess.managed_open(conn.assigns.auth_context.user_id, entity_type, prefix)
      import_records_with_access(conn, entity_type, access, scope, {:managed, module_id})
    else
      {:error, :managed_import_restricted} ->
        Response.forbidden(conn, "insufficient permissions")

      _no_import_function ->
        Response.send_problem(conn, Error.entity_type_managed())
    end
  end

  # D-093 / decision 0081 D4: a caller restricted to opening lines imports the stock opening line and no
  # other module-managed type (locations, catalog items and org data stay admin work).
  defp managed_import_allowed(conn, module_id, entity_type) do
    if import_type_restricted?(conn.assigns.auth_context) and
         not (module_id == "stock" and entity_type == "stock_opening_line"),
       do: {:error, :managed_import_restricted},
       else: :ok
  end

  defp import_records_with_access(conn, entity_type, access, scope, managed) do
    prefix = prefix!(conn)
    actor_id = conn.assigns.auth_context.user_id

    with {:ok, body, csv_rows} <- import_body(conn, entity_type, access, prefix),
         {:ok, records} <- records_within_cap(body),
         :ok <- check_record_export_schema_version(body),
         :ok <- check_import_entity_type_match(body, entity_type),
         {:ok, mode} <- check_upsert_by(body),
         :ok <- check_managed_mode(managed, mode),
         {:ok, dry_run?} <- check_dry_run(conn, body, managed),
         {:ok, atomic?} <- check_atomic(conn, managed),
         :ok <- import_scope_check(access, scope, mode, entity_type, records, prefix) do
      import_request_id = Ecto.UUID.generate()
      # GH #4091-batch2 item 4: an atomic import never commits next to a converter-refused row;
      # the good rows then run as a dry run so the answer still names every refused row.
      run_mode = import_run_mode(dry_run?, atomic?, csv_rows)

      case run_import_mode(
             mode,
             records,
             entity_type,
             actor_id,
             import_request_id,
             prefix,
             ImportAccess.new(access, scope),
             {managed, run_mode}
           ) do
        # REQ-606 (decision 0067 D6): upsert mode only. A retry is safe there (rows are addressed by
        # external ref and updated in place), so a full trigger backlog answers the provisional 503
        # for the whole request. Create mode never does: its idempotency key derives from a fresh
        # request id, so a re-POST would duplicate the committed entries; it reports the entry instead.
        {:ok, results} when mode == :upsert ->
          if backlog_full_in?(results) do
            conn
            |> Response.put_backlog_retry_after()
            |> Response.send_json(503, %{"error" => "trigger_backlog_full"})
          else
            import_results_ok(conn, results, csv_rows, dry_run?, applied_flag(atomic?, run_mode))
          end

        {:ok, results, applied?} ->
          if backlog_full_in?(results) do
            conn
            |> Response.put_backlog_retry_after()
            |> Response.send_json(503, %{"error" => "trigger_backlog_full"})
          else
            import_results_ok(conn, results, csv_rows, false, applied?)
          end

        {:ok, results} ->
          import_results_ok(conn, results, csv_rows, dry_run?, applied_flag(atomic?, run_mode))

        # REQ-651 D7: the dry run replay cap was exceeded; constant, nothing was written.
        {:error, :dry_run_unavailable} ->
          Response.unprocessable(
            conn,
            "dry_run unavailable: too many rows refused by the database"
          )

        # §6/INV-5, AC: a definition_not_found from the FIRST entry -- the
        # only entry this handler ever inspects for this outcome, since
        # entity_type/tenant are constant across the whole batch -- folds
        # to the SAME 404 create_record/2's own single-write path already
        # produces. No cross-tenant-specific pre-check is added here.
        {:error, {:definition_not_found, _entity_type}} ->
          Response.not_found(conn)

        # GH #2659 upsert mode only: a type that is absent OR denied to the
        # caller (one exit, design 4.5/5.2), decided before any entry is read.
        {:error, :not_found} ->
          Response.not_found(conn)

        # GH #2659: the tenant is not yet replayed to ENTITY_RECORD_CREATED v2;
        # constant, nothing was written.
        {:error, :event_schema_outdated} ->
          Response.service_unavailable(conn, "event_schema_outdated")
      end
    else
      # REQ-518 (2c-ii): one answer for a refused batch, whichever row or reason (R-5).
      {:error, :scope_refused} ->
        Response.not_found(conn)

      {:error, :malformed_json} ->
        Response.bad_request(conn, "request body must be a JSON object")

      {:error, :records_not_an_array} ->
        Response.unprocessable(conn, "records must be an array")

      {:error, :too_many_records, count} ->
        Response.payload_too_large(
          conn,
          "import batch of #{count} records exceeds the 200-record cap"
        )

      {:error, :unknown_record_export_schema_version, actual} ->
        Response.unprocessable(
          conn,
          "unknown record_export_schema_version: #{inspect(actual)}"
        )

      {:error, :import_entity_type_mismatch} ->
        Response.unprocessable(
          conn,
          "entity_type in the request body does not match the route's :entity_type path segment"
        )

      {:error, :invalid_upsert_by} ->
        Response.unprocessable(conn, "upsert_by must be \"external_ref\" when present")

      {:error, :managed_requires_upsert} ->
        Response.unprocessable(
          conn,
          "this entity type is imported with upsert_by external_ref only"
        )

      {:error, :invalid_dry_run} ->
        Response.unprocessable(conn, "dry_run must be true or false")

      {:error, :invalid_atomic} ->
        Response.unprocessable(conn, "atomic must be true or false")

      {:error, :atomic_not_offered} ->
        Response.unprocessable(
          conn,
          "atomic is offered only for module-managed types with an import function"
        )

      {:error, :dry_run_not_offered} ->
        Response.unprocessable(
          conn,
          "dry_run is offered only for module-managed types with an import function"
        )

      # GH #3182: a CSV body for a type the caller cannot see (absent, denied, or another
      # tenant's) is answered before the text is read, exactly like a nonexistent type.
      {:error, :csv_type_hidden} ->
        Response.not_found(conn)

      {:error, reason} when reason in @csv_refusals ->
        Response.unprocessable(conn, Map.fetch!(@csv_refusal_details, reason))

      {:error, reason} when reason in @xlsx_refusals ->
        Response.unprocessable(conn, Map.fetch!(@xlsx_refusal_details, reason))

      # The detail string stays the constant; the offending header names go to the uploader as
      # an extension member (up to 5, cut and printable only). No cell text is ever echoed.
      {:error, reason, %{headers: headers}} when reason in @xlsx_refusals ->
        Response.unprocessable_with(conn, Map.fetch!(@xlsx_refusal_details, reason), %{
          "code" => Atom.to_string(reason),
          "headers" => Enum.map(Enum.take(headers, 5), &printable_header/1)
        })
    end
  end

  @doc false
  # T-1609: the whole-file xlsx refusals of the user import answer exactly as the record import
  # does (same constant details, header names cut and printable, no cell text).
  def refuse_xlsx(conn, {:error, reason}) when reason in @xlsx_refusals,
    do: Response.unprocessable(conn, Map.fetch!(@xlsx_refusal_details, reason))

  def refuse_xlsx(conn, {:error, reason, %{headers: headers}}) when reason in @xlsx_refusals do
    Response.unprocessable_with(conn, Map.fetch!(@xlsx_refusal_details, reason), %{
      "code" => Atom.to_string(reason),
      "headers" => Enum.map(Enum.take(headers, 5), &printable_header/1)
    })
  end

  def refuse_xlsx(conn, _other), do: Response.unprocessable(conn, "xlsx file is not readable")

  @header_name_max 40
  defp printable_header(name) do
    name
    |> String.replace(~r/\p{C}/u, "")
    |> String.slice(0, @header_name_max)
  end

  # ── CSV body (GH #3182, REQ-557) ──────────────────────────────────────
  #
  # A `text/csv` request is turned into the usual export document by
  # `Letflow.Entities.CsvImport` and then runs the unchanged chain above. NOTE the deliberate
  # difference from JSON: a type the caller cannot see answers 404 BEFORE the 200-row cap and
  # the format checks (INV-5: a format error must not reveal that a type exists). The mode comes
  # from the query string (`?upsert_by=external_ref`) and is validated before the text is read.
  #
  # An `.xlsx` body (GH #3603, REQ-650) takes the same road through
  # `Letflow.Entities.XlsxImport`: same hidden-type 404 before the bytes are read, same cap,
  # same per-cell coercion and the same result merge. A module-managed type gets here only when
  # its module registered an import function (REQ-651); otherwise `handle_import_records/2`
  # answers 403 `entity_type_managed` first.

  defp import_body(conn, entity_type, access, prefix) do
    cond do
      media_type(conn) == "text/csv" -> csv_body(conn, entity_type, access, prefix)
      media_type(conn) == @xlsx_media_type -> xlsx_body(conn, entity_type, access, prefix)
      true -> with {:ok, body} <- object_body(conn), do: {:ok, body, nil}
    end
  end

  defp media_type(conn) do
    case Plug.Conn.get_req_header(conn, "content-type") do
      [value | _] -> value |> String.split(";") |> hd() |> String.trim() |> String.downcase()
      [] -> nil
    end
  end

  defp csv_body(conn, entity_type, access, prefix) do
    upsert_by = conn.query_params["upsert_by"]

    with {:open, _restricted} <- access,
         {:ok, %{definition_json: %{"fields" => fields}}} <-
           Definitions.get_active_definition_by_name(entity_type, prefix),
         {:ok, text} <- csv_text(conn),
         :ok <- csv_upsert_param(upsert_by),
         {:ok, rows} <-
           CsvImport.convert(text, fields,
             upsert: upsert_by == "external_ref",
             max_rows: @import_record_cap
           ) do
      rows_to_body(rows, entity_type, upsert_by)
    else
      :hidden ->
        {:error, :csv_type_hidden}

      {:error, reason} = error when reason in @csv_refusals or reason == :invalid_upsert_by ->
        error

      {:error, :too_many_records, _count} = error ->
        error

      _definition_unavailable ->
        {:error, :csv_type_hidden}
    end
  end

  defp xlsx_body(conn, entity_type, access, prefix) do
    upsert_by = conn.query_params["upsert_by"]

    with {:open, _restricted} <- access,
         {:ok, %{definition_json: %{"fields" => fields}}} <-
           Definitions.get_active_definition_by_name(entity_type, prefix),
         {:ok, bytes} <- xlsx_bytes(conn),
         :ok <- csv_upsert_param(upsert_by),
         {:ok, rows} <-
           XlsxImport.convert_detailed(bytes, fields,
             upsert: upsert_by == "external_ref",
             max_rows: @import_record_cap
           ) do
      rows_to_body(rows, entity_type, upsert_by)
    else
      :hidden ->
        {:error, :csv_type_hidden}

      {:error, reason} = error when reason in @xlsx_refusals or reason == :invalid_upsert_by ->
        error

      {:error, reason, %{headers: _}} = error when reason in @xlsx_refusals ->
        error

      {:error, :too_many_records, _count} = error ->
        error

      _definition_unavailable ->
        {:error, :csv_type_hidden}
    end
  end

  defp xlsx_bytes(%{body_params: %{"_xlsx" => bytes}}) when is_binary(bytes), do: {:ok, bytes}
  defp xlsx_bytes(_conn), do: {:error, :xlsx_unreadable}

  # The tail both file formats share: the converted entries as the REQ-320 export document.
  defp rows_to_body(rows, entity_type, upsert_by) do
    entries = for %{result: {:ok, entry}} <- rows, do: entry

    body =
      %{
        "record_export_schema_version" => @record_export_schema_version,
        "entity_type" => entity_type,
        "records" => entries
      }
      |> put_upsert_by(upsert_by)

    {:ok, body, rows}
  end

  defp csv_text(%{body_params: %{"_csv" => text}}) when is_binary(text), do: {:ok, text}
  defp csv_text(_conn), do: {:error, :csv_header_missing}

  defp csv_upsert_param(value) when value in [nil, "external_ref"], do: :ok
  defp csv_upsert_param(_other), do: {:error, :invalid_upsert_by}

  defp put_upsert_by(body, nil), do: body
  defp put_upsert_by(body, value), do: Map.put(body, "upsert_by", value)

  # An ok row takes the next result of the import (file order) and gains its physical line; a
  # row the converter refused becomes an error result with the constant reason and the header.
  defp merge_csv_rows(nil, json_results), do: json_results

  defp merge_csv_rows(rows, json_results), do: merge_rows(rows, json_results, [])

  defp merge_rows([], _results, acc), do: Enum.reverse(acc)

  defp merge_rows([%{line: line, result: {:ok, _entry}} | rows], [result | results], acc),
    do: merge_rows(rows, results, [Map.put(result, "line", line) | acc])

  defp merge_rows([%{line: line, result: {:error, reason, header}} | rows], results, acc) do
    detail = %{"type" => Atom.to_string(reason)}
    detail = if header, do: Map.put(detail, "header", header), else: detail

    error = %{
      "status" => "error",
      "line" => line,
      "source_record_id" => nil,
      "reason" => detail
    }

    merge_rows(rows, results, [error | acc])
  end

  # REQ-518 (2c-ii, AC 9), AFTER the structural checks (they concern the document, not a
  # resource) and BEFORE the first row is written: a scoped caller passes the type gate and EVERY
  # entry's scope value is checked, or the whole batch is refused with one answer and nothing
  # written (R-5). Upsert mode can update an existing record, so it is not offered to a scoped
  # caller (the same refusal). `:all` callers are not touched.
  defp import_scope_check(_access, :all, _mode, _entity_type, _records, _prefix), do: :ok

  defp import_scope_check(access, scope, mode, entity_type, records, prefix) do
    with :create <- mode,
         {:ok, declaration} <- write_type_gate(access, entity_type, scope, prefix),
         :ok <- ScopedWrites.check_batch(records, declaration, scope),
         :ok <- ScopedWrites.check_batch_references(entity_type, records, scope, prefix) do
      :ok
    else
      _refused ->
        ScopedLookup.emit_not_found(:EntitiesRecordsImport, :import)
        {:error, :scope_refused}
    end
  end

  # §7: rejects the WHOLE request past the 200-record cap, before entity-
  # type/definition resolution or any per-entry validation -- never a
  # silent truncation to the first 200.

  defp records_within_cap(body) do
    case Map.get(body, "records") do
      records when is_list(records) ->
        count = length(records)

        if count > @import_record_cap do
          {:error, :too_many_records, count}
        else
          {:ok, records}
        end

      _not_a_list ->
        {:error, :records_not_an_array}
    end
  end

  # §1/§3's ExportImport precedent: checked before tenant resolution or any
  # database touch, a distinct, NAMED error -- never conflated with a
  # generic validation failure.
  defp check_record_export_schema_version(body) do
    case Map.get(body, "record_export_schema_version") do
      @record_export_schema_version -> :ok
      other -> {:error, :unknown_record_export_schema_version, other}
    end
  end

  # §4: the document's own `entity_type` must match the route's
  # `:entity_type` path segment exactly, or 422 before any create_record/2
  # call.
  defp check_import_entity_type_match(body, entity_type) do
    case Map.get(body, "entity_type") do
      ^entity_type -> :ok
      _mismatch -> {:error, :import_entity_type_mismatch}
    end
  end

  # GH #2659 (design 5.1): after the entity_type match, so the existing error
  # ordering is unchanged. Absent -> today's create-only import; exactly
  # "external_ref" -> the idempotent upsert; anything else (null included) -> 422.
  defp import_results_ok(conn, results, csv_rows, dry_run?, applied) do
    json_results = Enum.map(results, &import_entry_result_json/1)
    body = %{"results" => merge_csv_rows(csv_rows, json_results)}
    # The member appears on a dry run only: every real-import answer is unchanged.
    body = if(dry_run?, do: Map.put(body, "dry_run", true), else: body)
    # `applied` appears only when the caller asked for `atomic=true`.
    Response.ok(conn, if(is_boolean(applied), do: Map.put(body, "applied", applied), else: body))
  end

  # `?atomic=true` (managed types with an import function only): the whole file in one
  # transaction, committed only when no row is refused. Absent/false = today's partial success.
  # With `dry_run=true` the dry run wins and nothing is written.
  defp check_atomic(conn, managed) do
    value = Plug.Conn.fetch_query_params(conn).query_params["atomic"]

    case {dry_run_flag(value), managed} do
      {{:ok, false}, _} -> {:ok, false}
      {{:ok, true}, {:managed, _}} -> {:ok, true}
      {{:ok, true}, nil} -> {:error, :atomic_not_offered}
      {:error, _} -> {:error, :invalid_atomic}
    end
  end

  defp import_run_mode(true, _atomic?, _csv_rows), do: :dry_run
  defp import_run_mode(false, false, _csv_rows), do: :real

  defp import_run_mode(false, true, csv_rows) do
    if Enum.any?(csv_rows || [], &match?(%{result: {:error, _, _}}, &1)),
      do: :dry_run,
      else: :atomic
  end

  # Only an atomic request reports `applied`; a forced dry run (converter-refused rows) says false.
  defp applied_flag(true, :dry_run), do: false
  defp applied_flag(_atomic?, _run_mode), do: nil

  # REQ-651: a managed type is imported by upsert only (D5).
  defp check_managed_mode({:managed, _module_id}, :create), do: {:error, :managed_requires_upsert}
  defp check_managed_mode(_managed, _mode), do: :ok

  # REQ-651 D7: `?dry_run=true` (any format) or `"dry_run": true` in a JSON body. A dry run of a
  # type that is not managed is refused, so it can never silently write.
  defp check_dry_run(conn, body, managed) do
    value = Map.get(body, "dry_run", Plug.Conn.fetch_query_params(conn).query_params["dry_run"])

    case {dry_run_flag(value), managed} do
      {{:ok, false}, _} -> {:ok, false}
      {{:ok, true}, {:managed, _}} -> {:ok, true}
      {{:ok, true}, nil} -> {:error, :dry_run_not_offered}
      {:error, _} -> {:error, :invalid_dry_run}
    end
  end

  defp dry_run_flag(nil), do: {:ok, false}
  defp dry_run_flag(value) when value in [true, "true"], do: {:ok, true}
  defp dry_run_flag(value) when value in [false, "false"], do: {:ok, false}
  defp dry_run_flag(_other), do: :error

  defp backlog_full_in?(results),
    do: Enum.any?(results, &match?({:error, _source_id, {:error, :trigger_backlog_full}}, &1))

  defp check_upsert_by(body) do
    case Map.fetch(body, "upsert_by") do
      :error -> {:ok, :create}
      {:ok, "external_ref"} -> {:ok, :upsert}
      {:ok, _other} -> {:error, :invalid_upsert_by}
    end
  end

  defp run_import_mode(
         :create,
         records,
         entity_type,
         actor_id,
         import_request_id,
         prefix,
         access_and_scope,
         _managed
       ),
       do:
         run_import(
           records,
           entity_type,
           actor_id,
           import_request_id,
           prefix,
           access_and_scope
         )

  # Pre-check once (the schema-version read, then the decision `RecordAccess.write/3` already
  # made), then the per-entry upsert. A scoped caller never reaches it (`import_scope_check/6`
  # refuses upsert mode for it), so the scope in the struct is always `:all`.
  defp run_import_mode(
         :upsert,
         records,
         entity_type,
         actor_id,
         import_request_id,
         prefix,
         %ImportAccess{access: access, scope: :all},
         {managed, run_mode}
       ) do
    with {:ok, restricted} <- ImportUpsert.precheck(access, prefix) do
      case managed do
        nil ->
          {:ok,
           ImportUpsert.run(records, entity_type, actor_id, import_request_id, restricted, prefix)}

        {:managed, module_id} when run_mode == :atomic ->
          ManagedImport.run_atomic(
            module_id,
            records,
            entity_type,
            actor_id,
            import_request_id,
            restricted,
            prefix
          )

        {:managed, module_id} ->
          ManagedImport.run(
            module_id,
            records,
            entity_type,
            actor_id,
            import_request_id,
            restricted,
            prefix,
            run_mode == :dry_run
          )
      end
    end
  end

  # §3: per-record partial success, not whole-batch atomicity --
  # create_record/2 commits its own transaction per call and is never
  # composed into an outer Multi here. The FIRST entry is inspected
  # specially only for the definition_not_found short-circuit (see
  # handle_import_records/2's comment); every entry (first included) still
  # contributes its own result to the accumulated list on every other
  # outcome.
  defp run_import([], _entity_type, _actor_id, _import_request_id, _prefix, _access),
    do: {:ok, []}

  defp run_import([first | rest], entity_type, actor_id, import_request_id, prefix, access) do
    case import_one_entry(first, 0, entity_type, actor_id, import_request_id, prefix, access) do
      {:error, _source_record_id, {:error, {:definition_not_found, _} = reason}} ->
        {:error, reason}

      first_result ->
        rest_results =
          rest
          |> Enum.with_index(1)
          |> Enum.map(fn {entry, index} ->
            import_one_entry(
              entry,
              index,
              entity_type,
              actor_id,
              import_request_id,
              prefix,
              access
            )
          end)

        {:ok, [first_result | rest_results]}
    end
  end

  # §3: `entry.record_id` is NEVER used to address/update an existing row --
  # create_record/2 always mints its own fresh record_id; `source_record_id`
  # is carried through purely for the caller's own reconciliation.
  # `deleted: true` on an entry is imported as a live create, identically to
  # a non-deleted one -- no create-then-delete reproduction (§3's explicit
  # scope cut). `idempotency_key` is derived from `(import_request_id,
  # source_record_id)` -- `import_request_id` is minted once per HTTP call
  # in handle_import_records/2, NEVER read from the document or the entry --
  # so two entries sharing a `record_id` WITHIN one call collide onto the
  # same key (intra-call dedup, via create_record/2's own duplicate-key
  # contract; GH #2543: only identical field_values dedupe, differing ones
  # give a per-entry idempotency_key_reuse), while two separate calls -- even a byte-identical re-POST --
  # each mint their own import_request_id and share no relationship at all.
  defp import_one_entry(
         entry,
         index,
         entity_type,
         actor_id,
         import_request_id,
         prefix,
         %ImportAccess{access: access, scope: scope}
       ) do
    source_record_id = Map.get(entry, "record_id")
    field_values = Map.get(entry, "field_values", %{})
    idempotency_key = import_idempotency_key(import_request_id, source_record_id, index)

    command_attrs = %{
      entity_type: entity_type,
      field_values: field_values,
      actor_id: actor_id,
      idempotency_key: idempotency_key,
      scope: scope
    }

    # GH #2784: the write point. A hidden type gets the result `Records` gives an absent type
    # (so the first-entry fold in `run_import/6` answers exactly as for an absent type); an entry
    # naming a restricted field is refused per entry before `Records`.
    result =
      case access do
        :hidden ->
          RecordAccess.hidden_result(entity_type)

        {:open, restricted} ->
          if RecordAccess.names_restricted?(field_values, restricted),
            do: {:error, :field_restricted},
            else: create_checked(command_attrs, prefix)
      end

    case result do
      {:ok, %{record: %Latest{record_id: record_id}}} ->
        {:ok, %{record_id: record_id, source_record_id: source_record_id}}

      {:error, _reason} = error ->
        {:error, source_record_id, error}
    end
  end

  # REQ-636: the reference check sits between the access decision and the store; a refused line
  # stores nothing and the other lines are unchanged (import is per-line partial success).
  defp create_checked(command_attrs, prefix) do
    case ReferenceCheck.check(command_attrs.entity_type, command_attrs.field_values, prefix) do
      :ok -> Records.create_record(command_attrs, prefix)
      {:error, {:reference_invalid, _names}} = refused -> refused
    end
  end

  # GH #2551: an entry without a record_id is keyed by its zero-based index in
  # the request so entries do not all collapse onto one `...:nil` key.
  defp import_idempotency_key(import_request_id, nil, index) do
    "entities-record-import:#{import_request_id}:idx:#{index}"
  end

  defp import_idempotency_key(import_request_id, source_record_id, _index) do
    "entities-record-import:#{import_request_id}:#{inspect(source_record_id)}"
  end

  # GH #2659 upsert mode: an ok entry also carries its outcome and the ref it was
  # filed under. Error entries never carry the ref (import_reason_json/1).
  defp import_entry_result_json(
         {:ok,
          %{
            record_id: record_id,
            source_record_id: source_record_id,
            outcome: outcome,
            external_ref: %Letflow.Entities.ExternalRef{} = external_ref
          }}
       ) do
    %{
      "status" => "ok",
      "record_id" => record_id,
      "source_record_id" => source_record_id,
      "outcome" => Atom.to_string(outcome),
      "external_ref" => Letflow.Entities.ExternalRef.to_payload(external_ref)
    }
  end

  defp import_entry_result_json(
         {:ok, %{record_id: record_id, source_record_id: source_record_id}}
       ) do
    %{"status" => "ok", "record_id" => record_id, "source_record_id" => source_record_id}
  end

  defp import_entry_result_json({:error, source_record_id, {:error, reason}}) do
    %{
      "status" => "error",
      "source_record_id" => source_record_id,
      "reason" => import_reason_json(reason)
    }
  end

  # Mirrors render_record_command/3's own Records.command_error() mapping
  # (unmodified reasons, just JSON-shaped instead of turned into an HTTP
  # status) -- so a failing entry's "reason" carries the same information a
  # standalone POST /entities/records/:entity_type call for that same entry
  # would surface.
  # The column a clerk fixes for a refusal that is bare in the module's own return value
  # (constants only, never cell text: INV-2/INV-5). Row-wide refusals (`node_not_found`,
  # `document_not_draft`, `lines_count`, `asset_row_invalid`, `card_inactive`) have no column.
  @reason_columns %{
    cycle: "parent_id",
    parent_inactive: "parent_id",
    parent_not_found: "parent_id",
    org_unit_mismatch: "org_unit_id",
    quantity_invalid: "quantity",
    asset_inventory_number_taken: "inventory_number",
    asset_inventory_number_locked: "inventory_number",
    asset_kind_invalid: "kind",
    asset_kind_locked: "kind",
    asset_currency_mismatch: "currency",
    asset_currency_unknown: "currency",
    asset_valid_until_not_allowed: "valid_until",
    external_ref_invalid: "external_ref_id",
    duplicate_external_ref_in_request: "external_ref_id"
  }

  # Stock opening lines keep the offending price field (`unit_price` or `line_value`).
  @doc false
  def import_reason_json({:price_invalid, field}) when field in ["unit_price", "line_value"],
    do: %{"type" => "price_invalid", "header" => field}

  def import_reason_json(reason) do
    json = base_reason_json(reason)

    case Map.fetch(@reason_columns, reason) do
      {:ok, column} -> Map.put_new(json, "header", column)
      :error -> json
    end
  end

  defp base_reason_json({:record_payload_invalid, violations}) do
    %{"type" => "record_payload_invalid", "violations" => Enum.map(violations, &violation_map/1)}
  end

  # GH #2689: the entity-side size cap; no field name, no size (INV-2).
  defp base_reason_json({:record_size_exceeded, which}) when which in [:value, :record] do
    %{"type" => "record_size_exceeded", "limit" => Atom.to_string(which)}
  end

  defp base_reason_json({:definition_not_found, entity_type}) do
    %{"type" => "definition_not_found", "entity_type" => entity_type}
  end

  # REQ-636: names the first failing field only; no received value, no case split (INV-5).
  defp base_reason_json({:reference_invalid, [field | _]}) do
    %{"type" => "reference_invalid", "field" => field}
  end

  defp base_reason_json({:payload_validation_failed, _errors}) do
    %{"type" => "payload_validation_failed"}
  end

  # REQ-550 slice I3 (owner choice C3, design
  # `docs/design/x-values-on-module-managed-types.md` section 5.3): an `x_` column or key of a
  # managed import is refused BY NAME. The name is the column the clerk has to fix, so it is
  # rendered like the other named refusals of this route.
  defp base_reason_json({:extension_key_refused, key}) when is_binary(key) do
    %{"type" => "extension_key_refused", "header" => key}
  end

  # GH #2543: two entries in one call sharing a `record_id` (so a key) but
  # with different field_values -- the second is refused, not dropped.
  defp base_reason_json(:idempotency_key_reuse) do
    %{"type" => "idempotency_key_reuse"}
  end

  # GH #2583: race only (the guard already refused managed types before the
  # body was read); constant, no detail, and not logged as an internal error.
  defp base_reason_json(:entity_type_managed) do
    %{"type" => "entity_type_managed"}
  end

  # GH #2654: the entry overlapped an activation of its type; nothing was
  # appended for it and a retry is safe. Constant, no type name.
  defp base_reason_json({:definition_changed, _entity_type}) do
    %{"type" => "definition_changed"}
  end

  # GH #2659 upsert mode: constant reasons, never the ref or the type name.
  @upsert_error_reasons ImportUpsert.error_reasons()

  defp base_reason_json(reason) when reason in @upsert_error_reasons do
    %{"type" => Atom.to_string(reason)}
  end

  defp base_reason_json({:entity_append_only, _entity_type}) do
    %{"type" => "entity_append_only"}
  end

  defp base_reason_json(reason)
       when reason in [:tenant_not_provisioned, :invalid_schema_name] do
    %{"type" => Atom.to_string(reason)}
  end

  # REQ-606: create-mode entry refused for a full trigger backlog; constant, no warning log.
  defp base_reason_json(:trigger_backlog_full), do: %{"type" => "trigger_backlog_full"}

  # REQ-651: a managed import function refused a reference cell. `field` is a constant of the
  # module (never cell text), so the header can be named (INV-2, INV-5).
  defp base_reason_json({reason, field})
       when reason in [:reference_not_found, :reference_inactive] and is_binary(field) do
    %{"type" => Atom.to_string(reason), "header" => field}
  end

  # REQ-652: the location tree's refusals, named as the Tree function's own atoms.
  defp base_reason_json(reason)
       when reason in [
              :cycle,
              :parent_inactive,
              :parent_not_found,
              :node_not_found,
              :field_not_allowed
            ] do
    %{"type" => Atom.to_string(reason)}
  end

  # REQ-654: the constant refusals of the org and lot write functions, named as their own atoms.
  defp base_reason_json(reason)
       when reason in [
              :unit_inactive,
              :unit_not_found,
              :legal_entity_inactive,
              :legal_entity_not_found,
              :site_inactive,
              :site_not_found,
              :position_inactive,
              :position_not_found,
              :position_not_in_unit,
              :user_not_found,
              :employee_inactive,
              :employee_not_found,
              :depth_exceeded,
              :node_has_grants,
              :item_inactive,
              :item_not_found,
              :lot_not_found
            ] do
    %{"type" => Atom.to_string(reason)}
  end

  defp base_reason_json({reason, key})
       when reason in [:field_not_allowed, :field_invalid] and is_binary(key) do
    %{"type" => Atom.to_string(reason), "header" => key}
  end

  # REQ-727: the stock opening line import's constant refusals (no cell text).
  defp base_reason_json(reason)
       when reason in [
              :document_not_draft,
              :org_unit_mismatch,
              :lines_count,
              :quantity_invalid,
              :price_invalid
            ] do
    %{"type" => Atom.to_string(reason)}
  end

  # REQ-850: the code_tag import's constant refusals (no cell text).
  defp base_reason_json(reason) when reason in [:value_invalid, :kind_invalid, :value_taken] do
    %{"type" => Atom.to_string(reason)}
  end

  # REQ-851: the code_assignment import's constant refusals (no cell text).
  defp base_reason_json(reason)
       when reason in [
              :target_type_not_allowed,
              :code_retired,
              :code_assigned,
              :assignment_conflict
            ] do
    %{"type" => Atom.to_string(reason)}
  end

  # REQ-762: the asset card import's constant refusals (no cell text).
  defp base_reason_json(reason)
       when reason in [
              :asset_kind_invalid,
              :asset_valid_until_not_allowed,
              :asset_kind_locked,
              :asset_inventory_number_locked,
              :asset_currency_mismatch,
              :asset_currency_unknown,
              :asset_inventory_number_taken,
              :asset_row_invalid,
              :card_inactive
            ] do
    %{"type" => Atom.to_string(reason)}
  end

  defp base_reason_json({:asset_field_required, header}) when is_binary(header) do
    %{"type" => "asset_field_required", "header" => header}
  end

  defp base_reason_json({:line_invalid, nil}), do: %{"type" => "line_invalid"}

  defp base_reason_json({:line_invalid, field}) when is_binary(field) do
    %{"type" => "line_invalid", "header" => field}
  end

  defp base_reason_json(other) do
    Logger.warning("entity record import entry failed: #{inspect(other)}")
    %{"type" => "internal_error"}
  end
end
