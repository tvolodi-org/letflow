/** EntityListBrowserPage — REQ-393
 *
 *  Tenant-agnostic entity-list browse screen: filter builder, sort control,
 *  page-size control, and cursor-paginated results table. Wired to
 *  `POST /entities/query` via `entitiesApi.queryRecords`.
 *
 *  Design: lib/letflow/design/req393-entity-list-query-ui.md
 *
 *  KEY INVARIANTS:
 *  - SortClause field is `dir`, not `direction` (api.ts:352).
 *  - DataTable columns have sortable: false (server-driven sort only).
 *  - Filter builder shows only fields with queried === true.
 *  - 422 (field_not_allowed) and 400 (page_size_too_large) are surfaced
 *    as inline messages, NOT toasts.
 *  - tenantId is resolved internally via useTenantScopedQueryKeys (not a prop).
 *  - Query fires on explicit "Search" button press, not on every keystroke.
 */

import { useMemo, useState, useEffect } from "react";
import { useParams } from "react-router-dom";
import { useQuery } from "@tanstack/react-query";
import { useIntl } from "react-intl";
import { entityViewsApi } from "@/api/entityViews";
import { P, useAccess } from "@/auth/access";
import { EntitiesIntlProvider } from "@/i18n/EntitiesIntlProvider";
import { isRedacted } from "@/lib/entities/fieldRedaction";
import { EntityViewBar } from "@/components/entities/EntityViewBar";
import { entitiesApi } from "@/api/entities";
import { buildFilters, toFilterRow } from "@/lib/entities/filterRows";
import { useTenantScopedQueryKeys } from "@/api/useTenantScopedQueryKeys";
import type {
  ApiError,
  EntityFieldDef,
  EntityQueryFilterClause,
  EntityQuerySortClause,
  EntityView,
} from "@/types/api";
import { classifyError } from "@/utils/classifyError";
import { PageLayout } from "@/components/ui/PageLayout";
import { DataTable, type DataTableColumn } from "@/components/ui/DataTable";
import { PaginationControls } from "@/components/ui/PaginationControls";
import { QueryStateBoundary } from "@/components/ui/QueryStateBoundary";
import {
  EntityFilterBuilder,
  type FilterRow,
} from "@/components/entities/EntityFilterBuilder";
import {
  fillEntityListBrowser,
  useEntityListBrowserTexts,
} from "./entityListBrowserMessages";
import { useGlossary } from "@/i18n/glossary";

// ── local state helpers ────────────────────────────────────────────────────────

interface SortControl {
  field: string | null;
  dir: "asc" | "desc";
}

function extractMessage(err: unknown, fallback: string): string {
  if (err && typeof err === "object") {
    const e = err as ApiError;
    // RFC 9457: human-readable detail is in details.detail; message is just the title
    const detail = e.details?.["detail"];
    if (typeof detail === "string" && detail.length > 0) return detail;
    if ("message" in e && typeof e.message === "string" && e.message.length > 0)
      return e.message;
  }
  return fallback;
}

/** Guard for the views list: only well-formed views reach the selector. */
function isEntityView(v: unknown): v is EntityView {
  if (!v || typeof v !== "object") return false;
  const o = v as Record<string, unknown>;
  return (
    typeof o["id"] === "string" &&
    typeof o["name"] === "string" &&
    Array.isArray(o["columns"]) &&
    Array.isArray(o["filter"]) &&
    Array.isArray(o["sort"])
  );
}

/** Cell text for a stored column that is not a definition field (system column). */
function plainCell(r: Record<string, unknown>, name: string): string {
  const raw = r[name];
  return raw == null || isRedacted(raw) ? "" : String(raw);
}

function statusOf(err: unknown): number | undefined {
  return err && typeof err === "object"
    ? (err as { status?: number }).status
    : undefined;
}

// ── component ─────────────────────────────────────────────────────────────────

// Server maximum is 200 (Pagination.max_page_size/0); never offer more.
export const PAGE_SIZE_OPTIONS = [25, 50, 100, 200] as const;

function EntityListBrowserPageInner(): React.ReactElement {
  const { entityType } = useParams<{ entityType: string }>();
  const safeEntityType = entityType ?? "";

  // T-5193: the texts of the screen in the UI language (the English literals of the read of
  // 23 Dec 2026). The shared words of the platform come from the glossary.
  const t = useEntityListBrowserTexts();
  const words = useGlossary();

  const tenantKeys = useTenantScopedQueryKeys();

  // ── filter / sort / page-size controls ──────────────────────────────────────
  const [filterRows, setFilterRows] = useState<FilterRow[]>([]);
  const [sort, setSort] = useState<SortControl>({ field: null, dir: "asc" });
  const [pageSize, setPageSize] = useState<number>(25);

  // ── pagination cursor stack ──────────────────────────────────────────────────
  const [cursorStack, setCursorStack] = useState<string[]>([]);
  const cursor =
    cursorStack.length > 0 ? cursorStack[cursorStack.length - 1] : undefined;

  // ── committed query params (only updated on Search press) ───────────────────
  const [committedFilters, setCommittedFilters] = useState<
    EntityQueryFilterClause[]
  >([]);
  const [committedSort, setCommittedSort] = useState<EntityQuerySortClause[]>(
    [],
  );
  const [committedPageSize, setCommittedPageSize] = useState<number>(25);
  const [pageSizeError, setPageSizeError] = useState<string | null>(null);
  const [queryError, setQueryError] = useState<string | null>(null);

  // ── entity definition fetch ──────────────────────────────────────────────────
  const definitionQuery = useQuery({
    queryKey: tenantKeys.entities.definition(safeEntityType),
    queryFn: () => entitiesApi.getActiveDefinition(safeEntityType),
    enabled: safeEntityType.length > 0,
  });

  // INV-5: a 404 on the active definition (restricted or non-existent type) is
  // indistinguishable from a permitted type with no records, so it renders the
  // empty list rather than the error boundary.
  const definitionNotFound =
    definitionQuery.isError &&
    (definitionQuery.error as unknown as ApiError | null)?.status === 404;

  const definition = definitionQuery.data;
  const fields: EntityFieldDef[] = useMemo(
    () => definition?.definition.fields ?? [],
    [definition],
  );

  // ── records query — fires with committed params ──────────────────────────────
  const recordsQuery = useQuery({
    queryKey: tenantKeys.entities.browserRecords(safeEntityType, {
      filters: committedFilters,
      sort: committedSort,
      pageSize: committedPageSize,
      cursor,
    }),
    queryFn: () =>
      entitiesApi.queryRecords(safeEntityType, {
        filters: committedFilters.length > 0 ? committedFilters : undefined,
        sort: committedSort.length > 0 ? committedSort : undefined,
        page_size: committedPageSize,
        cursor,
      }),
    enabled: safeEntityType.length > 0 && !definitionNotFound,
    retry: false,
  });

  // ── saved views (REQ-556) ───────────────────────────────────────────────────
  // A view holds layout only (columns, filter, sort). Records are still read by
  // the records query above, so server-side redaction applies to what is shown.
  const intl = useIntl();
  const canManage = useAccess().can(P.EntitiesViewsManage);
  const [activeViewId, setActiveViewId] = useState<string | null>(null);
  const [columnSel, setColumnSel] = useState<string[] | null>(null);
  const [viewBusy, setViewBusy] = useState(false);
  const [saveError, setSaveError] = useState<string | null>(null);
  const [deleteError, setDeleteError] = useState<string | null>(null);

  const viewsQuery = useQuery({
    queryKey: tenantKeys.entities.views(safeEntityType),
    queryFn: () => entityViewsApi.list(safeEntityType),
    enabled: safeEntityType.length > 0 && !definitionNotFound,
    retry: false,
  });
  const views: EntityView[] = useMemo(() => {
    const items = (viewsQuery.data as { items?: unknown } | undefined)?.items;
    return Array.isArray(items) ? items.filter(isEntityView) : [];
  }, [viewsQuery.data]);

  const fieldNames = useMemo(() => fields.map((f) => f.name), [fields]);
  const effectiveColumns = columnSel ?? fieldNames;

  const applyView = (view: EntityView) => {
    setActiveViewId(view.id);
    setColumnSel(view.columns);
    setFilterRows(view.filter.map(toFilterRow));
    setSort({
      field: view.sort[0]?.field ?? null,
      dir: view.sort[0]?.dir ?? "asc",
    });
    // The query uses the stored clauses as they are; the controls only display
    // them. The page-size control is not part of a view and stays as it is.
    setCursorStack([]);
    setCommittedFilters(view.filter);
    setCommittedSort(view.sort);
    setCommittedPageSize(pageSize);
  };

  const clearView = () => {
    setActiveViewId(null);
    setColumnSel(null);
    setFilterRows([]);
    setSort({ field: null, dir: "asc" });
    setCursorStack([]);
    setCommittedFilters([]);
    setCommittedSort([]);
    setCommittedPageSize(pageSize);
  };

  const handleSelectView = (id: string | null) => {
    setSaveError(null);
    setDeleteError(null);
    const view = id ? views.find((v) => v.id === id) : undefined;
    if (view) applyView(view);
    else clearView();
  };

  const handleToggleColumn = (name: string) => {
    setColumnSel(
      effectiveColumns.includes(name)
        ? effectiveColumns.filter((c) => c !== name)
        : [...effectiveColumns, name],
    );
  };

  const handleSaveView = async (name: string): Promise<boolean> => {
    setViewBusy(true);
    setSaveError(null);
    try {
      const created = await entityViewsApi.create({
        entity_type: safeEntityType,
        name,
        columns: effectiveColumns,
        filter: buildFilters(filterRows, fields),
        sort: sort.field ? [{ field: sort.field, dir: sort.dir }] : [],
      });
      await viewsQuery.refetch();
      setActiveViewId(created.id);
      return true;
    } catch (err) {
      const status = statusOf(err);
      setSaveError(
        intl.formatMessage({
          id:
            status === 409
              ? "entities.views.save.errorConflict"
              : status === 422
                ? "entities.views.save.errorInvalid"
                : "entities.views.save.errorGeneric",
        }),
      );
      return false;
    } finally {
      setViewBusy(false);
    }
  };

  const handleDeleteView = async () => {
    if (!activeViewId) return;
    setViewBusy(true);
    setDeleteError(null);
    try {
      await entityViewsApi.remove(activeViewId);
      clearView();
      await viewsQuery.refetch();
    } catch {
      setDeleteError(intl.formatMessage({ id: "entities.views.delete.error" }));
      await viewsQuery.refetch();
    } finally {
      setViewBusy(false);
    }
  };

  // surface API errors as inline messages instead of QueryStateBoundary fallbacks
  const recordsError = recordsQuery.error as ApiError | null | undefined;
  useEffect(() => {
    if (!recordsError) {
      setQueryError(null);
      setPageSizeError(null);
      return;
    }
    const msg = extractMessage(recordsError, t.errorGeneric);
    if (recordsError.status === 400) {
      setPageSizeError(t.pageSizeTooLarge);
      setQueryError(null);
    } else {
      setQueryError(msg);
      setPageSizeError(null);
    }
  }, [recordsError, t.errorGeneric, t.pageSizeTooLarge]);

  // ── table columns ────────────────────────────────────────────────────────────
  const columns: DataTableColumn<Record<string, unknown>>[] = useMemo(() => {
    if (fields.length === 0)
      return [
        {
          id: "record_id",
          header: "ID",
          accessor: (r) => String(r["record_id"] ?? ""),
          sortable: false,
        },
      ];
    return effectiveColumns.map((name) => {
      const f = fields.find((x) => x.name === name);
      if (!f)
        return {
          id: name,
          header: name,
          accessor: (r: Record<string, unknown>) => plainCell(r, name),
          sortable: false,
        };
      return {
      id: f.name,
      header: f.name,
      accessor: (r: Record<string, unknown>) => {
        const fv = r["field_values"] as Record<string, unknown> | undefined;
        const val = fv?.[f.name];
        // redacted by the server (key kept, sentinel value): show nothing, and
        // check before the type branches, which would coerce the value to a word
        if (val == null || isRedacted(val)) return "";
        if (f.type === "localized_text" && typeof val === "object") {
          const byLocale = val as Record<string, unknown>;
          const first = Object.values(byLocale).find(
            (v) => typeof v === "string" && (v as string).length > 0,
          );
          return typeof first === "string" ? first : "";
        }
        if (f.type === "boolean") return val ? words["common.yes"] : words["common.no"];
        return String(val);
      },
      sortable: false,
      };
    });
  }, [fields, effectiveColumns, words]);

  const rows = useMemo(
    () =>
      (recordsQuery.data?.items ?? []) as unknown as Record<string, unknown>[],
    [recordsQuery.data],
  );

  // ── pagination ───────────────────────────────────────────────────────────────
  const hasNextPage = recordsQuery.data?.next_cursor != null;
  const page = cursorStack.length + 1;

  const goNext = () => {
    if (!recordsQuery.data?.next_cursor) return;
    setCursorStack((prev) => [
      ...prev,
      recordsQuery.data!.next_cursor as string,
    ]);
  };
  const goPrev = () => setCursorStack((prev) => prev.slice(0, -1));

  // ── search handler ───────────────────────────────────────────────────────────
  const handleSearch = () => {
    const filters = buildFilters(filterRows, fields);
    const sortClauses: EntityQuerySortClause[] = sort.field
      ? [{ field: sort.field, dir: sort.dir }]
      : [];
    // reset to page 1 whenever committed params change
    setCursorStack([]);
    setCommittedFilters(filters);
    setCommittedSort(sortClauses);
    setCommittedPageSize(pageSize);
  };

  const defState = definitionQuery.isLoading
    ? "loading"
    : definitionQuery.isError && !definitionNotFound
      ? classifyError(definitionQuery.error)
      : "success";

  const inputStyle: React.CSSProperties = {
    border: "1px solid var(--border-default)",
    borderRadius: "var(--radius-sm)",
    padding: "var(--space-1) var(--space-2)",
    background: "var(--surface-card)",
    color: "var(--text-primary)",
  };

  const sectionStyle: React.CSSProperties = {
    display: "flex",
    flexDirection: "column",
    gap: "var(--space-3)",
    padding: "var(--space-4)",
    border: "1px solid var(--border-default)",
    borderRadius: "var(--radius-md)",
    background: "var(--surface-card)",
  };

  const errorBannerStyle: React.CSSProperties = {
    color: "var(--color-error-dark)",
    padding: "var(--space-2) var(--space-3)",
    border: "1px solid var(--border-error)",
    borderRadius: "var(--radius-sm)",
    background: "var(--color-error-light)",
  };

  return (
    <PageLayout title={fillEntityListBrowser(t.title, { entityType: safeEntityType })}>
      {/* Definition loading boundary */}
      <QueryStateBoundary
        state={defState}
        onRetry={() => void definitionQuery.refetch()}
      >
        <EntityViewBar
          views={views}
          activeViewId={activeViewId}
          onSelect={handleSelectView}
          fieldNames={fieldNames}
          selectedColumns={effectiveColumns}
          onToggleColumn={handleToggleColumn}
          canManage={canManage}
          onSave={handleSaveView}
          onDelete={() => void handleDeleteView()}
          saveError={saveError}
          deleteError={deleteError}
          busy={viewBusy}
        />

        {/* Filter builder */}
        <div style={sectionStyle} data-testid="filter-section">
          <strong>{t.filters}</strong>
          <EntityFilterBuilder
            fields={fields}
            rows={filterRows}
            onChange={setFilterRows}
          />
        </div>

        {/* Sort control */}
        <div
          style={{
            display: "flex",
            gap: "var(--space-3)",
            alignItems: "center",
          }}
          data-testid="sort-section"
        >
          <label htmlFor="sort-field">{t.sortBy}</label>
          <select
            id="sort-field"
            style={inputStyle}
            value={sort.field ?? ""}
            onChange={(e) =>
              setSort((s) => ({ ...s, field: e.target.value || null }))
            }
            data-testid="sort-field"
          >
            <option value="">{t.sortNone}</option>
            {fields.map((f) => (
              <option key={f.name} value={f.name}>
                {f.name}
              </option>
            ))}
          </select>
          <select
            id="sort-dir"
            style={inputStyle}
            value={sort.dir}
            onChange={(e) =>
              setSort((s) => ({ ...s, dir: e.target.value as "asc" | "desc" }))
            }
            data-testid="sort-dir"
          >
            <option value="asc">{t.sortAsc}</option>
            <option value="desc">{t.sortDesc}</option>
          </select>
        </div>

        {/* Page-size control */}
        <div
          style={{
            display: "flex",
            gap: "var(--space-3)",
            alignItems: "center",
          }}
          data-testid="page-size-section"
        >
          <label htmlFor="page-size">{t.pageSize}</label>
          <select
            id="page-size"
            style={inputStyle}
            value={pageSize}
            onChange={(e) => setPageSize(Number(e.target.value))}
            data-testid="page-size"
          >
            {PAGE_SIZE_OPTIONS.map((n) => (
              <option key={n} value={n}>
                {n}
              </option>
            ))}
          </select>
          {pageSizeError && (
            <span
              style={{ color: "var(--color-error-dark)" }}
              data-testid="page-size-error"
            >
              {pageSizeError}
            </span>
          )}
        </div>

        {/* Search button */}
        <div>
          <button
            onClick={handleSearch}
            disabled={recordsQuery.isLoading}
            data-testid="search-button"
            style={{
              padding: "var(--space-2) var(--space-4)",
              background: "var(--interactive-primary)",
              color: "var(--text-inverse)",
              border: "none",
              borderRadius: "var(--radius-sm)",
              cursor: recordsQuery.isLoading ? "not-allowed" : "pointer",
            }}
          >
            {recordsQuery.isLoading ? t.searching : t.search}
          </button>
        </div>

        {/* Query error banner */}
        {queryError && (
          <div style={errorBannerStyle} data-testid="query-error-banner">
            {queryError}
          </div>
        )}

        {/* Results table — wrapped in its own boundary */}
        <QueryStateBoundary
          state={
            recordsQuery.isLoading
              ? "loading"
              : recordsQuery.isError && !queryError && !pageSizeError
                ? classifyError(recordsQuery.error)
                : "success"
          }
          onRetry={() => void recordsQuery.refetch()}
        >
          <DataTable<Record<string, unknown>>
            columns={columns}
            data={rows}
            isLoading={recordsQuery.isLoading}
            emptyMessage={t.empty}
          />

          <PaginationControls
            page={page}
            pageSize={committedPageSize}
            totalItems={null}
            itemCount={rows.length}
            hasNextPage={hasNextPage}
            onPageChange={(p) => {
              if (p < page) goPrev();
              else goNext();
            }}
          />
        </QueryStateBoundary>
      </QueryStateBoundary>
    </PageLayout>
  );
}

export function EntityListBrowserPage(): React.ReactElement {
  const { entityType } = useParams<{ entityType: string }>();
  // key: a different entity type starts with fresh view/filter state
  return (
    <EntitiesIntlProvider>
      <EntityListBrowserPageInner key={entityType ?? ""} />
    </EntitiesIntlProvider>
  );
}

export default EntityListBrowserPage;
