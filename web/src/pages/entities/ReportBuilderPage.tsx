/** ReportBuilderPage — REQ-634 parts A and B
 *
 *  Lists, creates, edits and deletes the saved reports (`kind: "report"` of
 *  `/api/v1/entity-views`) of one entity type. The type comes from the route and is
 *  read-only in the editor. Part B adds the run panel: it replays the STORED report as one
 *  aggregate call plus (when the report has columns) one query call, shown as two tables.
 *
 *  Hiding the create/save/delete controls without EntitiesViewsManage is UX only: the
 *  server enforces the permission. The route itself is wrapped in
 *  RequirePermission(EntitiesQuery) by the router.
 */

import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { useParams, useSearchParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { reportViewsApi } from '@/api/entityViews'
import { entitiesApi } from '@/api/entities'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { P, useAccess } from '@/auth/access'
import { EntitiesIntlProvider } from '@/i18n/EntitiesIntlProvider'
import { buildFilters, toFilterRow } from '@/lib/entities/filterRows'
import { isRedacted } from '@/lib/entities/fieldRedaction'
import { EntityFilterBuilder, type FilterRow } from '@/components/entities/EntityFilterBuilder'
import { PageLayout } from '@/components/ui/PageLayout'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import type {
  EntityAggregateClause,
  EntityAggregateFn,
  EntityFieldDef,
  ReportCreateRequest,
  ReportUpdateRequest,
  ReportView,
} from '@/types/api'

const AGGREGATE_FNS: EntityAggregateFn[] = ['count', 'sum', 'avg', 'min', 'max']

interface AggregateRow {
  id: string
  fn: EntityAggregateFn
  field: string
}

interface GroupRow {
  id: string
  field: string
}

interface Draft {
  name: string
  filterRows: FilterRow[]
  groupBy: GroupRow[]
  aggregates: AggregateRow[]
  columnsText: string
  sortField: string
  sortDir: 'asc' | 'desc'
}

type Selection = { kind: 'none' } | { kind: 'new' } | { kind: 'open'; id: string }

type FieldErrors = Partial<Record<'name' | 'aggregates' | 'sort', string>>

interface ActionError {
  message: string
  retry: boolean
}

type Row = Record<string, string>

interface RunResult {
  summaryColumns: string[]
  summary: Row[]
  detailColumns: string[]
  detail: Row[] | null
}

/** The text of one cell of the run panel.
 *
 *  A field the caller may not read arrives with the server's redaction marker in place of
 *  its value (`Letflow.Entities.Query.FieldGrants`, the key kept). The marker is not data:
 *  its cell is empty, the way the record list browser renders it
 *  (`web/src/lib/entities/fieldRedaction.ts::isRedacted`). One rule for every table of the
 *  panel: the summary and the listing. */
function cell(v: unknown): string {
  if (v === null || v === undefined) return ''
  if (isRedacted(v)) return ''
  return typeof v === 'object' ? JSON.stringify(v) : String(v)
}

function uid(): string {
  return crypto.randomUUID()
}

function emptyDraft(): Draft {
  return {
    name: '',
    filterRows: [],
    groupBy: [],
    aggregates: [{ id: uid(), fn: 'count', field: '' }],
    columnsText: '',
    sortField: '',
    sortDir: 'asc',
  }
}

function draftFromReport(r: ReportView): Draft {
  return {
    name: r.name,
    filterRows: (r.filter ?? []).map(toFilterRow),
    groupBy: (r.group_by ?? []).map((g) => ({ id: uid(), field: g.field })),
    aggregates: (r.aggregates ?? []).map((a) => ({ id: uid(), fn: a.fn, field: a.field ?? '' })),
    columnsText: (r.columns ?? []).join(', '),
    sortField: r.sort?.[0]?.field ?? '',
    sortDir: r.sort?.[0]?.dir ?? 'asc',
  }
}

function parseColumns(text: string): string[] {
  return text
    .split(',')
    .map((c) => c.trim())
    .filter((c) => c.length > 0)
}

function statusOf(err: unknown): number | undefined {
  if (err && typeof err === 'object') {
    const s = (err as { status?: unknown }).status
    if (typeof s === 'number') return s
  }
  return undefined
}

function detailOf(err: unknown): string | undefined {
  if (err && typeof err === 'object') {
    const d = (err as { details?: Record<string, unknown> }).details?.['detail']
    if (typeof d === 'string') return d
  }
  return undefined
}

function ReportBuilderPageInner(): React.ReactElement {
  const { entityType } = useParams<{ entityType: string }>()
  const type = entityType ?? ''
  const intl = useIntl()
  const tenantKeys = useTenantScopedQueryKeys()
  const canManage = useAccess().can(P.EntitiesViewsManage)
  const canAggregate = useAccess().can(P.EntitiesAggregate)

  const [selection, setSelection] = useState<Selection>({ kind: 'none' })
  const [draft, setDraft] = useState<Draft>(emptyDraft)
  const [opening, setOpening] = useState(false)
  const [notFound, setNotFound] = useState(false)
  const [busy, setBusy] = useState(false)
  const [confirmOpen, setConfirmOpen] = useState(false)
  const [fieldErrors, setFieldErrors] = useState<FieldErrors>({})
  const [actionError, setActionError] = useState<ActionError | null>(null)
  // The stored report the run panel replays (never the unsaved draft) and its last result.
  const [openReport, setOpenReport] = useState<ReportView | null>(null)
  const [run, setRun] = useState<RunResult | null>(null)
  // A second submission while a request is in flight is a no-op, also within one tick.
  const pendingRef = useRef(false)
  const retryRef = useRef<(() => Promise<void>) | null>(null)

  const listQuery = useQuery({
    queryKey: tenantKeys.entities.reports(type),
    queryFn: () => reportViewsApi.list(type),
    enabled: type.length > 0,
    retry: false,
  })
  const reports = listQuery.data?.items ?? []

  // Definition field names feed the inputs; if the fetch fails they stay free text.
  const definitionQuery = useQuery({
    queryKey: tenantKeys.entities.definition(type),
    queryFn: () => entitiesApi.getActiveDefinition(type),
    enabled: type.length > 0,
    retry: false,
  })
  const fields: EntityFieldDef[] = useMemo(
    () => definitionQuery.data?.definition.fields ?? [],
    [definitionQuery.data],
  )
  const listId = 'report-field-names'

  const patch = (p: Partial<Draft>) => setDraft((d) => ({ ...d, ...p }))

  const failure = useCallback(
    (err: unknown): ActionError => {
      const status = statusOf(err)
      const id =
        status === 400
          ? 'entities.reports.error.badRequest'
          : status === 403
            ? 'entities.reports.error.forbidden'
            : status === 404
              ? 'entities.reports.error.notFound'
              : status === 409
                ? 'entities.reports.error.conflict'
                : status === 422
                  ? `entities.reports.error.unprocessable.${detailOf(err) ?? ''}`
                  : null
      if (id && status === 422 && !(id in intl.messages)) {
        return { message: intl.formatMessage({ id: 'entities.reports.error.unprocessable.unknown' }), retry: false }
      }
      if (id) return { message: intl.formatMessage({ id }), retry: false }
      if (status === undefined) {
        return { message: intl.formatMessage({ id: 'entities.reports.error.network' }), retry: true }
      }
      return { message: intl.formatMessage({ id: 'entities.reports.error.generic' }), retry: false }
    },
    [intl],
  )

  /** The run routes send free-text 422 details, not reason codes: one run-specific message. */
  const runFailure = useCallback(
    (err: unknown): ActionError =>
      statusOf(err) === 422
        ? { message: intl.formatMessage({ id: 'entities.reports.run.error.unprocessable' }), retry: false }
        : failure(err),
    [intl, failure],
  )

  /** Runs one request under the pending guard; the draft is never touched on failure. */
  const guarded = async (action: () => Promise<void>, mapError: (err: unknown) => ActionError = failure) => {
    if (pendingRef.current) return
    pendingRef.current = true
    setBusy(true)
    setActionError(null)
    retryRef.current = () => guarded(action, mapError)
    try {
      await action()
    } catch (err) {
      setActionError(mapError(err))
    } finally {
      pendingRef.current = false
      setBusy(false)
    }
  }

  const handleNew = () => {
    setSelection({ kind: 'new' })
    setOpenReport(null)
    setRun(null)
    setDraft(emptyDraft())
    setNotFound(false)
    setFieldErrors({})
    setActionError(null)
  }

  const handleOpen = async (id: string) => {
    if (pendingRef.current) return
    pendingRef.current = true
    setBusy(true)
    setOpening(true)
    setNotFound(false)
    setFieldErrors({})
    setActionError(null)
    retryRef.current = () => handleOpen(id)
    try {
      const report = await reportViewsApi.get(id)
      setDraft(draftFromReport(report))
      setSelection({ kind: 'open', id })
      setOpenReport(report)
      setRun(null)
    } catch (err) {
      if (statusOf(err) === 404) {
        setSelection({ kind: 'none' })
        setOpenReport(null)
        setRun(null)
        setNotFound(true)
      } else {
        setActionError(failure(err))
      }
    } finally {
      pendingRef.current = false
      setBusy(false)
      setOpening(false)
    }
  }

  // T-1874: `?open=<id>` (the Reports menu page) opens that report once on mount.
  const [searchParams] = useSearchParams()
  const openParam = searchParams.get('open')
  const deepLinkDone = useRef(false)
  useEffect(() => {
    if (!openParam || deepLinkDone.current) return
    deepLinkDone.current = true
    void handleOpen(openParam)
    // run once per mount: the page is keyed by entity type
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  const handleClose = () => {
    setSelection({ kind: 'none' })
    setOpenReport(null)
    setRun(null)
    setFieldErrors({})
    setActionError(null)
  }

  /** Local validation; returns the request body, or null (no request) with field messages set. */
  const validate = (): ReportUpdateRequest | null => {
    const errors: FieldErrors = {}
    const name = draft.name.trim()
    if (name.length === 0) errors.name = intl.formatMessage({ id: 'entities.reports.error.nameRequired' })
    const aggregates: EntityAggregateClause[] = draft.aggregates.map((a) => {
      const field = a.field.trim()
      return field ? { fn: a.fn, field } : { fn: a.fn }
    })
    // a non-count function needs a field to aggregate
    if (aggregates.length === 0 || aggregates.some((a) => a.fn !== 'count' && !a.field)) {
      errors.aggregates = intl.formatMessage({ id: 'entities.reports.error.aggregateRequired' })
    }
    const columns = parseColumns(draft.columnsText)
    const sortField = draft.sortField.trim()
    if (sortField && columns.length === 0) {
      errors.sort = intl.formatMessage({ id: 'entities.reports.error.sortNeedsColumns' })
    }
    setFieldErrors(errors)
    if (Object.keys(errors).length > 0) return null
    const body: ReportUpdateRequest = {
      name,
      filter: buildFilters(draft.filterRows, fields),
      group_by: draft.groupBy.filter((g) => g.field.trim()).map((g) => ({ field: g.field.trim() })),
      aggregates,
    }
    if (columns.length > 0) body.columns = columns
    if (sortField) body.sort = [{ field: sortField, dir: draft.sortDir }]
    return body
  }

  const handleSave = () => {
    if (!canManage || pendingRef.current) return
    const body = validate()
    if (!body) return
    void guarded(async () => {
      if (selection.kind === 'open') {
        const updated = await reportViewsApi.update(selection.id, body)
        setOpenReport(updated)
        setRun(null)
      } else {
        const create: ReportCreateRequest = { entity_type: type, ...body }
        const created = await reportViewsApi.create(create)
        setSelection({ kind: 'open', id: created.id })
        setOpenReport(created)
        setRun(null)
      }
      await listQuery.refetch()
    })
  }

  /** Replays the stored report: one aggregate call, plus one query call when it has columns. */
  const handleRun = () => {
    if (!canAggregate || !openReport || pendingRef.current) return
    const report = openReport
    void guarded(async () => {
      setRun(null)
      const columns = report.columns ?? []
      const groupBy = report.group_by ?? []
      const sort = report.sort ?? []
      const [agg, page] = await Promise.all([
        entitiesApi.aggregateRecords(type, {
          aggregates: report.aggregates ?? [],
          group_by: groupBy,
          filters: report.filter ?? [],
        }),
        columns.length > 0
          ? entitiesApi.queryRecords(type, {
              filters: report.filter ?? [],
              ...(sort.length > 0 ? { sort } : {}),
            })
          : Promise.resolve(null),
      ])
      const valueKeys: string[] = []
      for (const r of agg.results) {
        for (const k of Object.keys(r.values ?? {})) if (!valueKeys.includes(k)) valueKeys.push(k)
      }
      const groupFields = groupBy.map((g) => g.field)
      setRun({
        summaryColumns: [...groupFields, ...valueKeys],
        summary: agg.results.map((r) => {
          const row: Row = {}
          for (const f of groupFields) row[f] = cell(r.group?.[f])
          for (const k of valueKeys) row[k] = cell(r.values?.[k])
          return row
        }),
        detailColumns: columns,
        detail: page
          ? page.items.map((rec) => {
              const row: Row = {}
              for (const c of columns) row[c] = cell(rec.field_values?.[c])
              return row
            })
          : null,
      })
    }, runFailure)
  }

  const cellStyle: React.CSSProperties = {
    textAlign: 'left',
    padding: 'var(--space-2) var(--space-4)',
    borderBottom: '1px solid var(--border-default)',
  }
  const resultTable = (cols: string[], rows: Row[], emptyId: string) =>
    rows.length === 0 ? (
      <p>{intl.formatMessage({ id: emptyId })}</p>
    ) : (
      <div style={{ overflow: 'auto', maxHeight: '32rem' }}>
        <table style={{ width: '100%', borderCollapse: 'collapse' }}>
          <thead>
            <tr>
              {cols.map((c) => (
                <th key={c} style={cellStyle}>
                  {c}
                </th>
              ))}
            </tr>
          </thead>
          <tbody>
            {rows.map((row, i) => (
              <tr key={i}>
                {cols.map((c) => (
                  <td key={c} style={cellStyle}>
                    {row[c] ?? ''}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    )

  const handleDelete = () => {
    setConfirmOpen(false)
    if (!canManage || selection.kind !== 'open') return
    const id = selection.id
    void guarded(async () => {
      await reportViewsApi.remove(id)
      setSelection({ kind: 'none' })
      setOpenReport(null)
      setRun(null)
      await listQuery.refetch()
    })
  }

  const inputStyle: React.CSSProperties = {
    border: '1px solid var(--border-default)',
    borderRadius: 'var(--radius-sm)',
    padding: 'var(--space-1) var(--space-2)',
    background: 'var(--surface-card)',
    color: 'var(--text-primary)',
  }
  const sectionStyle: React.CSSProperties = {
    display: 'flex',
    flexDirection: 'column',
    gap: 'var(--space-3)',
    padding: 'var(--space-4)',
    border: '1px solid var(--border-default)',
    borderRadius: 'var(--radius-md)',
    background: 'var(--surface-card)',
  }
  const alertStyle: React.CSSProperties = { color: 'var(--color-error-dark)' }
  const readOnly = !canManage

  const editing = selection.kind !== 'none'

  return (
    <PageLayout
      title={`${intl.formatMessage({ id: 'entities.reports.title' })}: ${type}`}
      actions={
        canManage ? (
          <Button variant="primary" size="md" disabled={busy} onClick={handleNew} data-testid="report-new">
            {intl.formatMessage({ id: 'entities.reports.new.action' })}
          </Button>
        ) : undefined
      }
    >
      <datalist id={listId}>
        {fields.map((f) => (
          <option key={f.name} value={f.name} />
        ))}
      </datalist>

      <section style={sectionStyle} aria-label={intl.formatMessage({ id: 'entities.reports.list.label' })}>
        <strong>{intl.formatMessage({ id: 'entities.reports.list.label' })}</strong>
        <div
          data-testid={listQuery.isLoading ? 'reports-loading' : undefined}
          aria-label={listQuery.isLoading ? intl.formatMessage({ id: 'entities.reports.list.loading' }) : undefined}
        >
          <QueryStateBoundary
            state={listQuery.isLoading ? 'loading' : listQuery.isError ? classifyError(listQuery.error) : 'success'}
            onRetry={() => void listQuery.refetch()}
          >
        {reports.length === 0 && (
          <div data-testid="reports-empty">
            <p>{intl.formatMessage({ id: 'entities.reports.list.empty' })}</p>
            {canManage && (
              <Button variant="primary" size="sm" disabled={busy} onClick={handleNew} data-testid="report-empty-create">
                {intl.formatMessage({ id: 'entities.reports.list.emptyCreate' })}
              </Button>
            )}
          </div>
        )}
        {reports.length > 0 && (
          <ul data-testid="reports-list" style={{ listStyle: 'none', padding: 0, margin: 0 }}>
            {reports.map((r) => (
              <li key={r.id}>
                <button
                  type="button"
                  data-testid={`report-open-${r.id}`}
                  disabled={busy}
                  onClick={() => void handleOpen(r.id)}
                  style={{ ...inputStyle, cursor: busy ? 'not-allowed' : 'pointer' }}
                >
                  {r.name}
                </button>
              </li>
            ))}
          </ul>
        )}
          </QueryStateBoundary>
        </div>
        {opening && (
          <div data-testid="report-opening">{intl.formatMessage({ id: 'entities.reports.open.loading' })}</div>
        )}
        {notFound && (
          <div role="alert" data-testid="report-not-found" style={alertStyle}>
            {intl.formatMessage({ id: 'entities.reports.open.notFound' })}
          </div>
        )}
      </section>

      {editing && (
        <section style={sectionStyle} data-testid="report-editor">
          <strong>
            {intl.formatMessage({
              id: selection.kind === 'new' ? 'entities.reports.editor.titleNew' : 'entities.reports.editor.titleEdit',
            })}
          </strong>
          {readOnly && <p data-testid="report-readonly">{intl.formatMessage({ id: 'entities.reports.readOnly.notice' })}</p>}

          <label htmlFor="report-entity-type">{intl.formatMessage({ id: 'entities.reports.field.entityType' })}</label>
          <input id="report-entity-type" style={inputStyle} value={type} readOnly disabled />

          <label htmlFor="report-name">{intl.formatMessage({ id: 'entities.reports.field.name' })}</label>
          <input
            id="report-name"
            style={inputStyle}
            value={draft.name}
            disabled={readOnly}
            onChange={(e) => patch({ name: e.target.value })}
          />
          {fieldErrors.name && (
            <div role="alert" data-testid="report-name-error" style={alertStyle}>
              {fieldErrors.name}
            </div>
          )}

          <strong>{intl.formatMessage({ id: 'entities.reports.field.filter' })}</strong>
          <EntityFilterBuilder fields={fields} rows={draft.filterRows} onChange={(rows) => patch({ filterRows: rows })} />

          <strong>{intl.formatMessage({ id: 'entities.reports.field.groupBy' })}</strong>
          {draft.groupBy.map((g, i) => (
            <div key={g.id} style={{ display: 'flex', gap: 'var(--space-2)' }}>
              <input
                aria-label={intl.formatMessage({ id: 'entities.reports.field.groupBy' })}
                data-testid={`report-group-${i}`}
                list={listId}
                style={inputStyle}
                value={g.field}
                disabled={readOnly}
                onChange={(e) =>
                  patch({ groupBy: draft.groupBy.map((x) => (x.id === g.id ? { ...x, field: e.target.value } : x)) })
                }
              />
              {!readOnly && (
                <Button
                  variant="ghost"
                  size="sm"
                  onClick={() => patch({ groupBy: draft.groupBy.filter((x) => x.id !== g.id) })}
                >
                  {intl.formatMessage({ id: 'entities.reports.groupBy.remove' })}
                </Button>
              )}
            </div>
          ))}
          {!readOnly && (
            <div>
              <Button
                variant="secondary"
                size="sm"
                data-testid="report-group-add"
                onClick={() => patch({ groupBy: [...draft.groupBy, { id: uid(), field: '' }] })}
              >
                {intl.formatMessage({ id: 'entities.reports.groupBy.add' })}
              </Button>
            </div>
          )}

          <strong>{intl.formatMessage({ id: 'entities.reports.field.aggregates' })}</strong>
          {draft.aggregates.map((a, i) => (
            <div key={a.id} style={{ display: 'flex', gap: 'var(--space-2)', alignItems: 'center' }}>
              <select
                aria-label={intl.formatMessage({ id: 'entities.reports.aggregate.fn' })}
                data-testid={`report-agg-fn-${i}`}
                style={inputStyle}
                value={a.fn}
                disabled={readOnly}
                onChange={(e) =>
                  patch({
                    aggregates: draft.aggregates.map((x) =>
                      x.id === a.id ? { ...x, fn: e.target.value as EntityAggregateFn } : x,
                    ),
                  })
                }
              >
                {AGGREGATE_FNS.map((fn) => (
                  <option key={fn} value={fn}>
                    {fn}
                  </option>
                ))}
              </select>
              <input
                aria-label={intl.formatMessage({ id: 'entities.reports.aggregate.field' })}
                data-testid={`report-agg-field-${i}`}
                list={listId}
                style={inputStyle}
                value={a.field}
                disabled={readOnly}
                onChange={(e) =>
                  patch({ aggregates: draft.aggregates.map((x) => (x.id === a.id ? { ...x, field: e.target.value } : x)) })
                }
              />
              {!readOnly && (
                <Button
                  variant="ghost"
                  size="sm"
                  onClick={() => patch({ aggregates: draft.aggregates.filter((x) => x.id !== a.id) })}
                >
                  {intl.formatMessage({ id: 'entities.reports.aggregate.remove' })}
                </Button>
              )}
            </div>
          ))}
          {!readOnly && (
            <div>
              <Button
                variant="secondary"
                size="sm"
                data-testid="report-agg-add"
                onClick={() => patch({ aggregates: [...draft.aggregates, { id: uid(), fn: 'count', field: '' }] })}
              >
                {intl.formatMessage({ id: 'entities.reports.aggregate.add' })}
              </Button>
            </div>
          )}
          {fieldErrors.aggregates && (
            <div role="alert" data-testid="report-aggregates-error" style={alertStyle}>
              {fieldErrors.aggregates}
            </div>
          )}

          <label htmlFor="report-columns">{intl.formatMessage({ id: 'entities.reports.field.columns' })}</label>
          <input
            id="report-columns"
            list={listId}
            style={inputStyle}
            value={draft.columnsText}
            disabled={readOnly}
            onChange={(e) => patch({ columnsText: e.target.value })}
          />

          <label htmlFor="report-sort-field">{intl.formatMessage({ id: 'entities.reports.field.sort' })}</label>
          <div style={{ display: 'flex', gap: 'var(--space-2)' }}>
            <input
              id="report-sort-field"
              list={listId}
              style={inputStyle}
              value={draft.sortField}
              disabled={readOnly}
              onChange={(e) => patch({ sortField: e.target.value })}
            />
            <select
              aria-label={intl.formatMessage({ id: 'entities.reports.field.sort' })}
              data-testid="report-sort-dir"
              style={inputStyle}
              value={draft.sortDir}
              disabled={readOnly}
              onChange={(e) => patch({ sortDir: e.target.value as 'asc' | 'desc' })}
            >
              <option value="asc">{intl.formatMessage({ id: 'entities.reports.sort.asc' })}</option>
              <option value="desc">{intl.formatMessage({ id: 'entities.reports.sort.desc' })}</option>
            </select>
          </div>
          {fieldErrors.sort && (
            <div role="alert" data-testid="report-sort-error" style={alertStyle}>
              {fieldErrors.sort}
            </div>
          )}

          {actionError && (
            <div role="alert" data-testid="report-error" style={alertStyle}>
              {actionError.message}{' '}
              {actionError.retry && (
                <Button
                  variant="secondary"
                  size="sm"
                  data-testid="report-retry"
                  disabled={busy}
                  onClick={() => void retryRef.current?.()}
                >
                  {intl.formatMessage({ id: 'entities.reports.error.retry' })}
                </Button>
              )}
            </div>
          )}

          <div style={{ display: 'flex', gap: 'var(--space-3)' }}>
            {canManage && (
              <Button variant="primary" size="md" data-testid="report-save" disabled={busy} onClick={handleSave}>
                {intl.formatMessage({ id: busy ? 'entities.reports.saving' : 'entities.reports.save' })}
              </Button>
            )}
            {canManage && selection.kind === 'open' && (
              <Button variant="danger" size="md" data-testid="report-delete" disabled={busy} onClick={() => setConfirmOpen(true)}>
                {intl.formatMessage({ id: 'entities.reports.delete.action' })}
              </Button>
            )}
            <Button variant="secondary" size="md" data-testid="report-close" disabled={busy} onClick={handleClose}>
              {intl.formatMessage({ id: 'entities.reports.cancel' })}
            </Button>
          </div>

          {selection.kind === 'open' && openReport && openReport.id === selection.id && (
            <div style={{ display: 'flex', flexDirection: 'column', gap: 'var(--space-2)' }} data-testid="report-run-panel">
              <div>
                <Button
                  variant="primary"
                  size="md"
                  data-testid="report-run"
                  disabled={busy || !canAggregate}
                  onClick={handleRun}
                >
                  {intl.formatMessage({ id: busy ? 'entities.reports.run.running' : 'entities.reports.run.action' })}
                </Button>
              </div>
              {!canAggregate && (
                <p data-testid="report-run-missing-access">
                  {intl.formatMessage({ id: 'entities.reports.run.missingAccess' })}
                </p>
              )}
              {run && (
                <>
                  <strong>{intl.formatMessage({ id: 'entities.reports.run.summary.title' })}</strong>
                  <div data-testid="report-summary">
                    {resultTable(run.summaryColumns, run.summary, 'entities.reports.run.summary.empty')}
                  </div>
                  {run.detail && (
                    <>
                      <strong>{intl.formatMessage({ id: 'entities.reports.run.detail.title' })}</strong>
                      <div data-testid="report-detail">
                        {resultTable(run.detailColumns, run.detail, 'entities.reports.run.detail.empty')}
                      </div>
                    </>
                  )}
                </>
              )}
            </div>
          )}
          <ConfirmDialog
            open={confirmOpen}
            title={intl.formatMessage({ id: 'entities.reports.delete.confirmTitle' })}
            body={intl.formatMessage({ id: 'entities.reports.delete.confirmBody' })}
            confirmText={intl.formatMessage({ id: 'entities.reports.delete.confirmAction' })}
            cancelText={intl.formatMessage({ id: 'entities.reports.delete.cancelAction' })}
            confirmVariant="danger"
            isLoading={busy}
            onConfirm={handleDelete}
            onCancel={() => setConfirmOpen(false)}
          />
        </section>
      )}
    </PageLayout>
  )
}

export function ReportBuilderPage(): React.ReactElement {
  const { entityType } = useParams<{ entityType: string }>()
  // key: a different entity type starts with a fresh editor
  return (
    <EntitiesIntlProvider>
      <ReportBuilderPageInner key={entityType ?? ''} />
    </EntitiesIntlProvider>
  )
}

export default ReportBuilderPage
