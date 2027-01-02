defmodule Letflow.Modules.MesCore.Router do
  @moduledoc """
  MES M2 (REQ-926, version 0.6.0), M3 (REQ-927, version 0.7.0), M4b (REQ-929, version 0.9.0), M6 part 1
  (REQ-931, version 0.10.0) and M7 (REQ-932, version 0.12.0), M8 (REQ-933, version 0.13.0) and M11 (REQ-937, version 0.19.0): the recipe, work order, batch record, batch
  movement, QC sample and lot trace routes of module `mes_core`, mounted by `Letflow.Routers.Modules` at `/api/v1/modules/mes_core`. A thin layer over
  the writers of `Letflow.Modules.MesCore.Recipes`, `Letflow.Modules.MesCore.WorkOrders` and
  `Letflow.Modules.MesCore.Qc`, which are called unchanged.

  | Route | Permission | Delegate | Ok |
  |---|---|---|---|
  | `POST /recipes` (`product_item_id`, `code`, `name`) | `MesRecipeManage` | `create_recipe/3` | 201 |
  | `POST /recipes/:id/versions` | `MesRecipeManage` | `create_version/3` | 201 |
  | `POST /recipes/:id/versions/:version_id/lines` (`item_id`, `uom_id`, `quantity`, optional `tolerance_pct`) | `MesRecipeManage` | `add_line/4` | 201 |
  | `POST /recipes/:id/versions/:version_id/approve` | `MesRecipeManage` | `approve_version/3` | 200 |
  | `GET /recipes` | `MesRecipeRead` | `ReadApi.list_active/2` | 200 `items` |
  | `GET /recipes/:id` | `MesRecipeRead` | recipe and its versions | 200 |
  | `GET /recipes/:id/versions/:version_id` | `MesRecipeRead` | version and its lines | 200 |
  | `POST /work-orders` (`recipe_version_id`, `quantity`, `uom_id`) | `MesWorkOrderManage` | `create_work_order/3` | 201 |
  | `POST /work-orders/:id/transition` (`to`) | `MesWorkOrderManage` | `transition/4` | 200 |
  | `POST /work-orders/:id/batches` (`lot_code`, `quantity`) | `MesWorkOrderManage` | `record_batch/4` | 201 |
  | `GET /work-orders` | `MesWorkOrderRead` | `Recipes.all/2` | 200 `items` |
  | `GET /work-orders/:id` | `MesWorkOrderRead` | order and its batch records | 200 |
  | `POST /work-orders/:id/consume` (`lines`: `lot_id`, `location_id`, `quantity`, optional `uom_id`, `responsible_id`) | `MesBatchPost` | `BatchMovements.consume/4` | 200 |
  | `POST /work-orders/:id/produce` (`lot_code`, `location_id`, `quantity`, optional `responsible_id`) | `MesBatchPost` | `BatchMovements.produce/4` | 200 |
  | `GET /work-orders/:id/batch-movements` | `MesWorkOrderRead` or `MesRecipeRead` | `BatchMovements.movements/3` | 200 `items` |
  | `POST /batches/:batch_id/samples` (no body field) | `MesQcManage` | `Qc.draw_sample/4` | 201 |
  | `POST /samples/:sample_id/results` (`parameter`, `value`, optional `limit_min`, `limit_max`, `unit`) | `MesQcManage` | `Qc.add_result/4` | 201 |
  | `POST /samples/:sample_id/decide` (`decision`: `release`, `hold`, `reject`; optional `note`) | `MesQcManage` and `CatalogLotQuality` | `Qc.decide_lot/5` | 200 |
  | `GET /batches/:batch_id/samples` | `MesQcRead` | the batch's samples, each with its `lines` | 200 `items` |
  | `GET /samples/:sample_id` | `MesQcRead` | sample and its `lines` | 200 |
  | `GET /trace/backward/:lot_id` | `MesTraceRead` and `StockRead` | `Trace.backward/3` | 200 `lot`, `chain` |
  | `GET /trace/forward/:lot_id` | `MesTraceRead` and `StockRead` | `Trace.forward/3` | 200 `lot`, `movements` |
  | `GET /batches/:batch_id/report` | `MesBatchReportRead` | `BatchReport.read/2` | 200 the report map |
  | `POST /work-orders/:id/deviations` (`category`, `description`) | `MesDeviationManage` | `Deviations.raise_deviation/4` | 201 |
  | `POST /deviations/:id/signatures` (`meaning`: `prepared`, `verified`, `approved`, `released`) | `MesDeviationManage` | `Deviations.sign/4` | 201 `signer_id`, `meaning`, `signed_at`, `deviation_id` |
  | `POST /deviations/:id/close` (no body field) | `MesDeviationManage` | `Deviations.close_deviation/3` | 200 `status` closed |
  | `GET /deviations/:id` | `MesDeviationRead` | the deviation and its `signatures` ordered by `signed_at` | 200 |
  | `GET /work-orders/:id/deviations` | `MesDeviationRead` | the deviations of the order ordered by `deviation_no` | 200 `items` |
  | `GET /lots/:lot_id/certificate` (M11, REQ-937) | `MesCertificateRead` | `Certificate.read/2` | 200 the certificate map |
  | `GET /lots/:lot_id/certificate/print[?lang=ru\|kk\|en&format=pdf\|docx]` (M11b, T-5505) | `MesCertificateRead` | `Certificate.read/2`, `PrintNames.certificate/3`, `FormCertificate.data/3`, `FormPrint.build/5 (tenant:)` | 200 `application/pdf` (or `.docx`) |
  | `GET /batches/:batch_id/report/print[?lang=ru\|kk\|en&format=pdf\|docx]` (M8b2, REQ-934) | `MesBatchReportRead` | `BatchReport.read/2`, `PrintNames.batch_report/3`, `FormBatchReport.data/3`, `FormPrint.build/5 (tenant:)` | 200 `application/pdf` (or `.docx`) |

  Deviations (M9 part 2, REQ-935): `deviation_no`, `status`, `raised_by` and `raised_at` are set by the writer only;
  a body key outside `category` and `description` is 422 `field_not_allowed`. 409: `order_not_in_progress`.
  422: `category_invalid` (field `category`), `description_invalid` (field `description`). A work order or
  deviation id of another type or company, malformed or unknown, is the uniform 404.
  Sign and close (M9 part 3, REQ-935): the signer is the acting user, never a body key; a body key outside
  `meaning` is 422 `field_not_allowed` and a close body with any key too. 409: `already_signed` (the same signer
  twice), `deviation_closed`, `not_signed` (close without a signature), `raiser_cannot_approve` (the raiser signs a
  meaning other than `prepared`), `not_approved` (close without an `approved` signature by another person). 422: `meaning_invalid` (field `meaning`).

  Certificate of a lot (M11): no body, no Idempotency-Key, no write; query parameters are ignored. An unknown,
  other-type, malformed or foreign lot is the uniform 404.

  Certificate print (M11b): `lang` default `ru`, `format` default `pdf`; no body, no Idempotency-Key, no write;
  the tenant comes from the token only. An unknown, malformed or foreign lot is the uniform 404. 422:
  `invalid_lang`, `invalid_format`, `print_unsupported_character`, `pdf_own_template`. The two headers of REQ-943
  (`x-letflow-template-layout`, `x-letflow-own-template`; `FormPrint.build_marked/5`, as the stock prints): a docx
  print of a company copy that no longer passes the check answers 200 with the standard layout (`standard-fallback`,
  `outdated`; REQ-943 supersedes the 422 `form_template_outdated` of REQ-934); a copy that cannot be checked is a 500.

  Batch report (M8): no body, no Idempotency-Key, no write; query parameters are ignored. An unknown,
  malformed or foreign batch is the uniform 404.

  Batch report print (M8b2): `lang` default `ru`, `format` default `pdf`; no body, no Idempotency-Key, no write;
  the tenant comes from the token only. An unknown, malformed or foreign batch is the uniform 404. 422:
  `invalid_lang`, `invalid_format`, `print_unsupported_character`, `pdf_own_template`. The two headers of REQ-943
  (`x-letflow-template-layout`, `x-letflow-own-template`; `FormPrint.build_marked/5`, as the stock prints): a docx
  print of a company copy that no longer passes the check answers 200 with the standard layout (`standard-fallback`,
  `outdated`; REQ-943 supersedes the 422 `form_template_outdated` of REQ-934); a copy that cannot be checked is a 500.

  Trace (M7): a read of the stock ledger through `Letflow.Ledger.authorize/3` (the caller needs `StockRead`
  too; a refusal of that authorization is the uniform 404, as the stock reads answer). No body, no
  Idempotency-Key, no write; query parameters are ignored and the lot id is the path's. An unknown, foreign or
  malformed lot is the uniform 404. No cursor and no limit on the movements (open item, plan section 13).

  QC (M6): `decide` sets the sample status AND the lot status of the batch (`release` to `released`, `hold`
  to `quarantine`, `reject` to `rejected`) through `CatalogItems.set_lot_quality/4` in one transaction, so a
  refused lot move leaves the sample as it was. The caller needs `CatalogLotQuality` as well (checked
  with the tenant role overlay before any write: 403 `not permitted`, nothing written). 404: no lot of the
  batch (`lot_not_found`). 409 also: `no_results`, `results_out_of_limits`, `transition_not_allowed`. 422:
  `decision_invalid` (field `decision`), `note_invalid` (field `note`). `sample_no`, `status`, `drawn_by`,
  `line_no` and `in_limits` are set by the writer only. 409: `order_not_sampleable`, `sample_decided`. 422:
  `parameter_invalid`, `value_invalid`, `unit_invalid`, `limit_invalid` (field `limit_min`, also when
  `limit_max` is the bad one: the writer gives one reason for both). A batch or sample id of another
  type or company, malformed or unknown, is the uniform 404.

  Movements (M4b): the server fixes the cause, the sign, the related document, the org unit, the mark
  and the lot status; a body key outside the route's list (those included) is 422 `field_not_allowed`.
  The posting runs as the caller, who needs `MesBatchPost` and the stock post permission (403
  `write_not_permitted` otherwise). A refusal of the stock ledger or of its guard keeps the engine's
  own answer (409 `insufficient_balance`, 409 `posting_held`, ...) and writes nothing. 409:
  `order_not_in_progress`, `no_batches`, `version_not_approved`, `lot_code_taken`, `item_inactive`,
  `definition_not_active`, `idempotency_key_reuse`. 422: `lines_invalid`, `item_not_in_recipe`,
  `unit_mismatch`, `location_not_linked`, `quantity_invalid`, `lot_invalid`. An unknown or foreign
  lot or location is the uniform 404. The read needs `StockRead` too (the legs are stock ledger rows).

  Work order (M3): `number`, `status`, `batch_no`, `recorded_by` and `recorded_at` are set by the writers
  only; a body key outside the allow-list is 422 `field_not_allowed`. 409: `version_not_approved`,
  `transition_refused`, `no_batches`, `order_not_in_progress`. 422: `status_invalid` (field `to`),
  `uom_invalid`, `quantity_invalid`, `lot_invalid` (field `lot_code`). There is no route that updates or
  deletes a batch record.

  Approval freeze: a version with status approved or superseded refuses `lines` and a second `approve`
  with 409 `version_frozen`; a new version is always allowed (a change is a new version).

  The tenant is `conn.assigns.scoped_opts` and the actor `conn.assigns.auth_context.user_id` (INV-1,
  INV-10): no route takes either from the path or the body. Every write needs an `Idempotency-Key`
  header (400 `idempotency_key_required` when missing or longer than 200 bytes). The recipe routes
  answer a replayed key with the STORED RESULT of the first call (the same record, the same status,
  no second row and no second audit entry); a different request under the same key is refused with
  409 `idempotency_key_reuse` and writes nothing (the rule lives in the recipe writers, which own
  it; see `Letflow.Modules.MesCore.Recipes`). The other writes refuse a replayed key with a plain
  refusal and write nothing: it answers 409 `idempotency_key_reuse` (the raise route; on
  the sign route the same signer's replay answers `already_signed` and on the close route a replay answers
  `deviation_closed`, because those rules run before the key is looked at). A body key
  outside the route's allow-list (`status`, `approved_by`, `approved_at`, `version_no`, ...) is 422
  `field_not_allowed`, so a status changes only through the approve route (D-170).

  Refusals: an id of another type, of another company, malformed or unknown, and a version that does not
  belong to the recipe of the path, are one 404 (INV-5). An unknown or inactive product or item in a body
  is 422 naming the field (a foreign company's id is indistinguishable from an unknown one). 409:
  `recipe_exists`, `code_taken`, `no_lines`, `version_frozen`, `idempotency_key_reuse`.
  """

  use Letflow.Api.AuthorizedRouter

  alias Letflow.Api.Error
  alias Letflow.Api.ModuleGuard
  alias Letflow.Api.Response
  alias Letflow.Documents.CompanyFacts
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.PrintHeaders
  alias Letflow.Entities.TypeExtensions
  alias Letflow.Modules.MesCore.BatchMovements
  alias Letflow.Modules.MesCore.BatchReport
  alias Letflow.Modules.MesCore.Certificate
  alias Letflow.Modules.MesCore.Deviations
  alias Letflow.Modules.MesCore.FormBatchReport
  alias Letflow.Modules.MesCore.FormCertificate
  alias Letflow.Modules.MesCore.PrintNames
  alias Letflow.Modules.MesCore.Qc
  alias Letflow.Modules.MesCore.Recipes
  alias Letflow.Modules.MesCore.Trace
  alias Letflow.Modules.MesCore.WorkOrders
  alias Letflow.Modules.ReadApi
  alias Letflow.Modules.RouterKit

  @recipe "mes_recipe"
  @version "mes_recipe_version"
  @line "mes_recipe_line"
  @order "mes_work_order"
  @batch "mes_batch_record"
  @deviation "mes_deviation"
  @signature "mes_signature"
  @sample "mes_qc_sample"
  @result "mes_qc_result"
  @max_key 200
  # The language suffixes a company template may ask a name in (`FormTemplate.Keys.suffixes/0`).
  @suffix_langs %{"kk" => :kk, "ru" => :ru}

  @not_found [
    :recipe_not_found,
    :version_not_found,
    :order_not_found,
    :lot_not_found,
    :location_not_found,
    :responsible_not_found,
    :batch_not_found,
    :sample_not_found,
    :deviation_not_found,
    :not_found
  ]
  @conflict [
    :recipe_exists,
    :code_taken,
    :no_lines,
    :version_frozen,
    :version_not_approved,
    :transition_refused,
    :no_batches,
    :order_not_in_progress,
    :lot_code_taken,
    :item_inactive,
    :order_not_sampleable,
    :sample_decided,
    :not_signed,
    :already_signed,
    :raiser_cannot_approve,
    :not_approved,
    :deviation_closed,
    :no_results,
    :results_out_of_limits,
    :transition_not_allowed,
    :definition_not_active,
    :idempotency_key_reuse
  ]
  @fields %{
    code_invalid: "code",
    name_invalid: "name",
    product_not_found: "product_item_id",
    item_not_found: "item_id",
    uom_invalid: "uom_id",
    quantity_invalid: "quantity",
    tolerance_invalid: "tolerance_pct",
    status_invalid: "to",
    lot_invalid: "lot_code",
    lines_invalid: "lines",
    item_not_in_recipe: "lines",
    unit_mismatch: "uom_id",
    location_not_linked: "location_id",
    parameter_invalid: "parameter",
    value_invalid: "value",
    unit_invalid: "unit",
    limit_invalid: "limit_min",
    decision_invalid: "decision",
    note_invalid: "note",
    category_invalid: "category",
    description_invalid: "description",
    meaning_invalid: "meaning"
  }

  authz_post "/recipes", :MesRecipeManage do
    write(conn, &check_record_document(&1, ["product_item_id", "code", "name"]), 201, fn prefix,
                                                                                         body,
                                                                                         opts ->
      Recipes.create_recipe(prefix, body, opts)
    end)
  end

  authz_post "/recipes/:id/versions", :MesRecipeManage do
    write(conn, [], 201, fn prefix, _body, opts ->
      Recipes.create_version(prefix, conn.params["id"], opts)
    end)
  end

  authz_post "/recipes/:id/versions/:version_id/lines", :MesRecipeManage do
    write(conn, ["item_id", "uom_id", "quantity", "tolerance_pct"], 201, fn prefix, body, opts ->
      with {:ok, vid} <- own_version(prefix, conn.params) do
        Recipes.add_line(prefix, vid, body, opts)
      end
    end)
  end

  authz_post "/recipes/:id/versions/:version_id/approve", :MesRecipeManage do
    write(conn, [], 200, fn prefix, _body, opts ->
      with {:ok, vid} <- own_version(prefix, conn.params) do
        Recipes.approve_version(prefix, vid, opts)
      end
    end)
  end

  authz_get "/recipes", :MesRecipeRead do
    case ReadApi.list_active(prefix!(conn), @recipe) do
      {:ok, items} -> Response.ok(conn, %{"items" => items})
      {:error, _} -> Response.not_found(conn)
    end
  end

  authz_get "/recipes/:id", :MesRecipeRead do
    prefix = prefix!(conn)

    with {:ok, rid} <- Recipes.fetch(prefix, conn.params["id"], @recipe, :recipe_not_found),
         {:ok, recipe} <- ReadApi.lookup(prefix, rid, [@recipe]) do
      versions = prefix |> Recipes.rows(@version, "recipe_id", rid) |> as_records("version_no")
      Response.ok(conn, Map.put(recipe, "versions", versions))
    else
      _ -> Response.not_found(conn)
    end
  end

  authz_get "/recipes/:id/versions/:version_id", :MesRecipeRead do
    prefix = prefix!(conn)

    with {:ok, vid} <- own_version(prefix, conn.params),
         {:ok, version} <- ReadApi.lookup(prefix, vid, [@version]) do
      lines = prefix |> Recipes.rows(@line, "version_id", vid) |> as_records("line_no")
      Response.ok(conn, Map.put(version, "lines", lines))
    else
      _ -> Response.not_found(conn)
    end
  end

  authz_post "/work-orders", :MesWorkOrderManage do
    write(conn, ["recipe_version_id", "quantity", "uom_id"], 201, fn prefix, body, opts ->
      WorkOrders.create_work_order(prefix, body, opts)
    end)
  end

  authz_post "/work-orders/:id/transition", :MesWorkOrderManage do
    write(conn, ["to"], 200, fn prefix, body, opts ->
      WorkOrders.transition(prefix, conn.params["id"], body["to"], opts)
    end)
  end

  authz_post "/work-orders/:id/batches", :MesWorkOrderManage do
    write(conn, ["lot_code", "quantity"], 201, fn prefix, body, opts ->
      WorkOrders.record_batch(prefix, conn.params["id"], body, opts)
    end)
  end

  authz_post "/work-orders/:id/consume", :MesBatchPost do
    write(conn, &check_consume/1, 200, fn prefix, body, opts ->
      BatchMovements.consume(prefix, conn.params["id"], body, with_credential(conn, opts))
    end)
  end

  authz_post "/work-orders/:id/produce", :MesBatchPost do
    write(conn, ["lot_code", "location_id", "quantity", "responsible_id"], 200, fn prefix,
                                                                                   body,
                                                                                   opts ->
      BatchMovements.produce(prefix, conn.params["id"], body, with_credential(conn, opts))
    end)
  end

  authz_get "/work-orders/:id/batch-movements", :MesWorkOrderRead, or_key: :MesRecipeRead do
    with {:ok, authorized} <- Letflow.Ledger.authorize(conn, "stock", :read),
         {:ok, items} <- BatchMovements.movements(prefix!(conn), conn.params["id"], authorized) do
      Response.ok(conn, %{"items" => items})
    else
      :error -> Response.send_problem(conn, Error.forbidden("not permitted"))
      {:error, :order_not_found} -> Response.not_found(conn)
      {:error, _} -> Response.internal_error(conn)
    end
  end

  authz_get "/work-orders", :MesWorkOrderRead do
    items = prefix!(conn) |> Recipes.all(@order) |> as_records("number")
    Response.ok(conn, %{"items" => items})
  end

  authz_get "/work-orders/:id", :MesWorkOrderRead do
    prefix = prefix!(conn)

    with {:ok, oid} <- Recipes.fetch(prefix, conn.params["id"], @order, :order_not_found),
         {:ok, order} <- ReadApi.lookup(prefix, oid, [@order]) do
      batches = prefix |> Recipes.rows(@batch, "work_order_id", oid) |> as_records("batch_no")
      Response.ok(conn, Map.put(order, "batches", batches))
    else
      _ -> Response.not_found(conn)
    end
  end

  authz_post "/batches/:batch_id/samples", :MesQcManage do
    write(conn, [], 201, fn prefix, body, opts ->
      Qc.draw_sample(prefix, conn.params["batch_id"], body, opts)
    end)
  end

  # Only the keys are checked here: the writer refuses a value that is not text with its own reason.
  authz_post "/samples/:sample_id/results", :MesQcManage do
    keys = ["parameter", "value", "limit_min", "limit_max", "unit"]

    write(conn, &only_keys(&1, keys), 201, fn prefix, body, opts ->
      Qc.add_result(prefix, conn.params["sample_id"], body, opts)
    end)
  end

  # The lot quality permission is checked here, with the role overlay, before any write (403 when missing).
  authz_post "/samples/:sample_id/decide", :MesQcManage do
    write(conn, &check_decide(conn, &1), 200, fn prefix, body, opts ->
      Qc.decide_lot(prefix, conn.params["sample_id"], body["decision"], body, opts)
    end)
  end

  authz_get "/batches/:batch_id/samples", :MesQcRead do
    prefix = prefix!(conn)

    case Recipes.fetch(prefix, conn.params["batch_id"], @batch, :batch_not_found) do
      {:ok, bid} ->
        items =
          prefix
          |> Recipes.rows(@sample, "batch_record_id", bid)
          |> as_records("sample_no")
          |> Enum.map(&with_lines(prefix, &1))

        Response.ok(conn, %{"items" => items})

      {:error, _} ->
        Response.not_found(conn)
    end
  end

  authz_get "/samples/:sample_id", :MesQcRead do
    prefix = prefix!(conn)

    with {:ok, sid} <-
           Recipes.fetch(prefix, conn.params["sample_id"], @sample, :sample_not_found),
         {:ok, sample} <- ReadApi.lookup(prefix, sid, [@sample]) do
      Response.ok(conn, with_lines(prefix, sample))
    else
      _ -> Response.not_found(conn)
    end
  end

  authz_get "/lots/:lot_id/certificate", :MesCertificateRead do
    case Certificate.read(prefix!(conn), conn.params["lot_id"]) do
      {:ok, certificate} -> Response.ok(conn, certificate)
      {:error, _} -> Response.not_found(conn)
    end
  end

  authz_get "/lots/:lot_id/certificate/print", :MesCertificateRead do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, lang} <- print_lang(query["lang"]),
         {:ok, format} <- print_format(query["format"]),
         {:ok, certificate} <- Certificate.read(prefix!(conn), conn.params["lot_id"]) do
      data = certificate_data(conn, certificate)

      case FormPrint.build_marked(
             FormCertificate.form(),
             data.(lang),
             Atom.to_string(lang),
             format,
             tenant: prefix!(conn),
             actor_id: actor_id(conn),
             localize: fn code -> data.(Map.fetch!(@suffix_langs, code)) end
           ) do
        {:ok, bin, marks} ->
          send_print(conn, bin, format, print_name(certificate), marks)

        {:error, :unsupported_glyph} ->
          RouterKit.unprocessable(conn, "print_unsupported_character", %{})

        {:error, :lang_not_supported} ->
          RouterKit.unprocessable(conn, "invalid_lang", %{})

        {:error, :pdf_own_template} ->
          RouterKit.unprocessable(conn, "pdf_own_template", %{})

        {:error, reason} when reason in [:pdf_busy, :pdf_unavailable, :pdf_not_possible] ->
          RouterKit.unprocessable(conn, Atom.to_string(reason), %{})

        {:error, _} ->
          Response.internal_error(conn)
      end
    else
      {:invalid, reason} -> RouterKit.unprocessable(conn, reason, %{})
      {:error, _} -> Response.not_found(conn)
    end
  end

  authz_get "/batches/:batch_id/report", :MesBatchReportRead do
    case BatchReport.read(prefix!(conn), conn.params["batch_id"]) do
      {:ok, report} -> Response.ok(conn, report)
      {:error, _} -> Response.not_found(conn)
    end
  end

  authz_get "/batches/:batch_id/report/print", :MesBatchReportRead do
    query = Plug.Conn.fetch_query_params(conn).query_params

    with {:ok, lang} <- print_lang(query["lang"]),
         {:ok, format} <- print_format(query["format"]),
         {:ok, report} <- BatchReport.read(prefix!(conn), conn.params["batch_id"]) do
      names = PrintNames.batch_report(prefix!(conn), tenant_id(conn), report)

      case FormPrint.build_marked(
             FormBatchReport.form(),
             FormBatchReport.data(report, names, lang),
             Atom.to_string(lang),
             format,
             tenant: prefix!(conn),
             actor_id: actor_id(conn),
             localize: fn code ->
               FormBatchReport.data(report, names, Map.fetch!(@suffix_langs, code))
             end
           ) do
        {:ok, bin, marks} ->
          send_print(conn, bin, format, report_name(report), marks)

        {:error, :unsupported_glyph} ->
          RouterKit.unprocessable(conn, "print_unsupported_character", %{})

        {:error, :lang_not_supported} ->
          RouterKit.unprocessable(conn, "invalid_lang", %{})

        {:error, :pdf_own_template} ->
          RouterKit.unprocessable(conn, "pdf_own_template", %{})

        {:error, reason} when reason in [:pdf_busy, :pdf_unavailable, :pdf_not_possible] ->
          RouterKit.unprocessable(conn, Atom.to_string(reason), %{})

        {:error, _} ->
          Response.internal_error(conn)
      end
    else
      {:invalid, reason} -> RouterKit.unprocessable(conn, reason, %{})
      {:error, _} -> Response.not_found(conn)
    end
  end

  authz_post "/work-orders/:id/deviations", :MesDeviationManage do
    write(conn, ["category", "description"], 201, fn prefix, body, opts ->
      Deviations.raise_deviation(prefix, conn.params["id"], body, opts)
    end)
  end

  authz_post "/deviations/:id/signatures", :MesDeviationManage do
    write(conn, ["meaning"], 201, fn prefix, body, opts ->
      Deviations.sign(prefix, conn.params["id"], body, opts)
    end)
  end

  authz_post "/deviations/:id/close", :MesDeviationManage do
    write(conn, [], 200, fn prefix, _body, opts ->
      Deviations.close_deviation(prefix, conn.params["id"], opts)
    end)
  end

  authz_get "/deviations/:id", :MesDeviationRead do
    prefix = prefix!(conn)

    with {:ok, did} <- Recipes.fetch(prefix, conn.params["id"], @deviation, :deviation_not_found),
         {:ok, dev} <- ReadApi.lookup(prefix, did, [@deviation]) do
      sigs =
        prefix
        |> Recipes.rows(@signature, "deviation_id", did)
        |> Enum.map(fn {_id, fv} ->
          Map.take(fv, ["signer_id", "meaning", "signed_at"])
        end)
        |> Enum.sort_by(& &1["signed_at"])

      Response.ok(conn, Map.put(dev, "signatures", sigs))
    else
      _ -> Response.not_found(conn)
    end
  end

  authz_get "/work-orders/:id/deviations", :MesDeviationRead do
    prefix = prefix!(conn)

    case Recipes.fetch(prefix, conn.params["id"], @order, :order_not_found) do
      {:ok, oid} ->
        items =
          prefix |> Recipes.rows(@deviation, "work_order_id", oid) |> as_records("deviation_no")

        Response.ok(conn, %{"items" => items})

      {:error, _} ->
        Response.not_found(conn)
    end
  end

  authz_get "/trace/backward/:lot_id", :MesTraceRead do
    trace(conn, &Trace.backward/3)
  end

  authz_get "/trace/forward/:lot_id", :MesTraceRead do
    trace(conn, &Trace.forward/3)
  end

  authz_unmatched(:ordinary)

  # -- request plumbing ----------------------------------------------------------------------------

  defp prefix!(conn), do: Keyword.fetch!(conn.assigns.scoped_opts, :prefix)

  # The data of the certificate per language: one read of the names, the pure mapper per language and
  # the facts of the company its BIN names (`CompanyFacts`, for a company's own template).
  defp certificate_data(conn, certificate) do
    prefix = prefix!(conn)
    names = PrintNames.certificate(prefix, tenant_id(conn), certificate)

    fn lang ->
      CompanyFacts.add(
        prefix,
        FormCertificate.data(certificate, names, lang),
        Atom.to_string(lang)
      )
    end
  end

  defp tenant_id(conn), do: conn.assigns |> Map.get(:auth_context, %{}) |> Map.get(:tenant_id)

  defp print_lang(nil), do: {:ok, :ru}
  defp print_lang("ru"), do: {:ok, :ru}
  defp print_lang("kk"), do: {:ok, :kk}
  defp print_lang("en"), do: {:ok, :en}
  defp print_lang(_), do: {:invalid, "invalid_lang"}

  defp print_format(nil), do: {:ok, :pdf}
  defp print_format("pdf"), do: {:ok, :pdf}
  defp print_format("docx"), do: {:ok, :docx}
  defp print_format(_), do: {:invalid, "invalid_format"}

  defp send_print(conn, bin, format, stem, marks) do
    {type, ext} =
      case format do
        :pdf ->
          {"application/pdf", "pdf"}

        :docx ->
          {"application/vnd.openxmlformats-officedocument.wordprocessingml.document", "docx"}
      end

    name = stem <> "." <> ext

    conn
    |> Plug.Conn.put_resp_content_type(type, nil)
    |> Plug.Conn.put_resp_header("content-disposition", ~s(attachment; filename="#{name}"))
    |> Plug.Conn.put_resp_header("cache-control", "no-store")
    |> PrintHeaders.put(marks)
    |> Plug.Conn.send_resp(200, bin)
  end

  # The caller of the print: the actor of the fallback row of an outdated company copy (REQ-943).
  defp actor_id(conn), do: conn.assigns |> Map.get(:auth_context, %{}) |> Map.get(:user_id)

  # The file name of a print: the batch report is named after its batch, the certificate after its lot.
  defp report_name(report), do: "batch-report-" <> safe(get_in(report, ["batch", "batch_no"]))

  defp print_name(certificate), do: "certificate-" <> safe(get_in(certificate, ["lot", "code"]))

  defp safe(value), do: Regex.replace(~r/[^A-Za-z0-9._-]/, to_string(value), "_")

  # The ledger read authorization decides first; its refusal and an unknown lot are the same 404.
  defp trace(conn, fun) do
    with {:ok, authorized} <- Letflow.Ledger.authorize(conn, "stock", :read),
         {:ok, body} <- fun.(prefix!(conn), authorized, conn.path_params["lot_id"]) do
      Response.ok(conn, body)
    else
      _ -> Response.not_found(conn)
    end
  end

  # The posting runs as the caller: the task completion needs the caller's own sign-in credential.
  defp with_credential(conn, opts),
    do: Map.put(opts, :credential, Map.get(conn.assigns.auth_context, :credential))

  # `lines` is a list of maps of text values, each with the listed keys only.
  defp check_consume(body) when is_map(body) do
    with :ok <- RouterKit.check_keys(body, ["lines"]) do
      case Map.get(body, "lines") do
        lines when is_list(lines) ->
          Enum.reduce_while(lines, :ok, fn
            line, :ok when is_map(line) ->
              case check_body(line, [
                     "lot_id",
                     "location_id",
                     "quantity",
                     "uom_id",
                     "responsible_id"
                   ]) do
                :ok -> {:cont, :ok}
                error -> {:halt, error}
              end

            _line, :ok ->
              {:halt, {:error, {:field_invalid, "lines"}}}
          end)

        _ ->
          {:error, {:field_invalid, "lines"}}
      end
    end
  end

  defp check_consume(_body), do: {:error, {:field_invalid, "body"}}

  defp check_decide(conn, body) do
    case ModuleGuard.check(conn, :CatalogLotQuality) do
      {:ok, _} -> check_body(body, ["decision", "note"])
      :error -> :error
    end
  end

  # Unlike `RouterKit.check_keys/2` the keys here are optional: only an unknown key is refused.
  defp only_keys(body, allowed) do
    case Enum.find(Map.keys(body), &(&1 not in allowed)) do
      nil -> :ok
      extra -> {:error, {:field_not_allowed, extra}}
    end
  end

  # `allowed` is the list of text keys of the body, or a function that checks a body of another shape.
  defp write(conn, allowed, status, fun) do
    with {:ok, actor} <- Ecto.UUID.cast(conn.assigns.auth_context.user_id),
         {:ok, key} <- idempotency_key(conn),
         :ok <- check_shape(conn.body_params, allowed) do
      opts = %{actor_id: actor, idempotency_key: key}
      render(conn, fun.(prefix!(conn), conn.body_params, opts), status)
    else
      :error -> Response.send_problem(conn, Error.forbidden("not permitted"))
      {:error, :idempotency_key_required} -> key_required(conn)
      {:error, _} = refusal -> render(conn, refusal, status)
    end
  end

  defp idempotency_key(conn) do
    case Plug.Conn.get_req_header(conn, "idempotency-key") do
      [key] when byte_size(key) in 1..@max_key ->
        if String.valid?(key) and String.trim(key) != "",
          do: {:ok, key},
          else: {:error, :idempotency_key_required}

      _ ->
        {:error, :idempotency_key_required}
    end
  end

  defp check_shape(%{"_json" => _}, _allowed), do: {:error, {:field_invalid, "body"}}
  defp check_shape(body, check) when is_function(check, 1), do: check.(body)
  defp check_shape(body, allowed), do: check_body(body, allowed)

  # Only the keys of the route, and only text values: a crafted `status` or `approved_by` is refused.
  defp check_body(%{"_json" => _}, _allowed), do: {:error, {:field_invalid, "body"}}

  defp check_body(body, allowed) when is_map(body) do
    case Enum.find(Map.keys(body), &(&1 not in allowed)) do
      nil ->
        case Enum.find(body, fn {_k, v} -> not is_binary(v) end) do
          nil -> :ok
          {key, _} -> {:error, {:field_invalid, key}}
        end

      extra ->
        {:error, {:field_not_allowed, extra}}
    end
  end

  defp check_body(_other, _allowed), do: {:error, {:field_invalid, "body"}}

  # REQ-550 slice I3 (design `docs/design/x-values-on-module-managed-types.md` section 5.3): the
  # body of a route that takes a record document of an EXTENSIBLE type (`mes_recipe`) DROPS an
  # `x_` key instead of refusing it. The other bodies of this router (a line of a closed type, an
  # action) keep their own check.
  defp check_record_document(%{"_json" => _}, _allowed), do: {:error, {:field_invalid, "body"}}

  defp check_record_document(body, allowed) when is_map(body),
    do: check_body(Map.drop(body, TypeExtensions.extension_keys(body)), allowed)

  # The version of the path must belong to the recipe of the path (INV-5: otherwise the same 404).
  defp own_version(prefix, params) do
    with {:ok, rid} <- Recipes.fetch(prefix, params["id"], @recipe, :recipe_not_found),
         {:ok, vid} <- Recipes.fetch(prefix, params["version_id"], @version, :version_not_found),
         {:ok, %{"recipe_id" => ^rid}} <- ReadApi.lookup(prefix, vid, [@version]) do
      {:ok, vid}
    else
      {:ok, _other_recipe} -> {:error, :version_not_found}
      {:error, _} = error -> error
    end
  end

  defp with_lines(prefix, %{"record_id" => sid} = sample) do
    lines = prefix |> Recipes.rows(@result, "sample_id", sid) |> as_records("line_no")
    Map.put(sample, "lines", lines)
  end

  defp as_records(rows, order_key) do
    rows
    |> Enum.map(fn {id, fv} -> Map.put(fv, "record_id", id) end)
    |> Enum.sort_by(& &1[order_key])
  end

  # -- answers -------------------------------------------------------------------------------------

  # The engine's own refusals of the posting keep the answer My Tasks gives.
  defp render(conn, {:error, {:completion, refusal}}, _status), do: refused(conn, refusal)

  defp render(conn, {:error, reason}, _status) when reason in @not_found,
    do: Response.not_found(conn)

  defp render(conn, {:error, reason}, _status) when reason in @conflict,
    do: Response.send_problem(conn, with_reason(Error.conflict("request refused"), reason))

  defp render(conn, {:error, reason}, _status) when is_map_key(@fields, reason),
    do: RouterKit.unprocessable(conn, Atom.to_string(reason), %{"field" => @fields[reason]})

  defp render(conn, result, status),
    do: RouterKit.render(conn, result, status, "mes_core", @not_found)

  defp refused(conn, {:entity_write_refused_detailed, index, code, wire, details}),
    do: Response.entity_write_refused_detailed(conn, code, wire, index, details)

  defp refused(conn, {:entity_write_refused, :contention, code}),
    do: Response.entity_write_refused(conn, code, nil)

  defp refused(conn, {:entity_write_refused, index, code}),
    do: Response.entity_write_refused(conn, code, index)

  defp refused(conn, :module_upgrade_required), do: Response.module_upgrade_required(conn)

  defp refused(conn, :entity_write_needs_reactivation),
    do: Response.entity_write_needs_reactivation(conn)

  defp refused(conn, {:instance_execution_error, _type, _affected}),
    do:
      Response.send_problem(conn, with_reason(Error.conflict("request refused"), :posting_failed))

  defp refused(conn, _other), do: Response.internal_error(conn)

  defp with_reason(problem, reason),
    do: %{problem | extensions: %{"reason" => Atom.to_string(reason)}}

  defp key_required(conn) do
    problem = Error.bad_request("Idempotency-Key header is required")

    Response.send_problem(conn, %{problem | extensions: %{"reason" => "idempotency_key_required"}})
  end
end
