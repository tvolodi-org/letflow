import { Fragment, useMemo, useState } from 'react'
import { useIntl } from 'react-intl'
import { Navigate } from 'react-router-dom'
import { useQuery, keepPreviousData, type UseQueryResult } from '@tanstack/react-query'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { usersApi } from '@/api/identity'
import { AuditIntlProvider } from '@/i18n/AuditIntlProvider'
import { auditApi, type AuditEntry, type AuditLogFilters } from '@/api/audit'
import type { CursorPage } from '@/types/api'
import { JsonDiffView } from '@/components/ui/JsonDiffView'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { FilterBar } from '@/components/ui/FilterBar'
import { Select } from '@/components/ui/Select'
import { P, useAccess, AccessPending } from '@/auth/access'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Button } from '@/components/ui/Button'
import { PaginationControls } from '@/components/ui/PaginationControls'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { getRetryAfterSeconds } from '@/utils/getRetryAfterSeconds'
import { formatDateTime } from '@/i18n/format'
import { useGlossary } from '@/i18n/glossary'
import { useTenantSettings } from '@/hooks/useTenantSettings'
import { auditFromInstant, auditToInstant, auditZone } from './auditRange'

// NOTE: this table keeps native <table> markup rather than DataTable
// (REQ-274) because each row supports an inline expand-to-diff affordance
// (a second <tr> rendering JsonDiffView) that DataTable's column/row model
// has no concept of -- DataTable supports only sorting, not expandable
// sub-rows (see its moduledoc). Colours are still fully tokenized, and
// pagination is delegated to PaginationControls (cursor-based: totalItems
// is unknown, so hasNextPage drives the Next button per PaginationControls'
// own documented cursor-pagination case).

// The range of the filter is two DAYS (the shared date field gives the day in the UI language's format);
// the server wants instants, so the screen turns the days into the instants of the tenant time zone
// (`auditRange.ts`).

function isFilterRangeValid(from?: string, to?: string): boolean {
  if (!from || !to) return true
  return new Date(from).getTime() <= new Date(to).getTime()
}

export function useAuditLog(filters: AuditLogFilters): UseQueryResult<CursorPage<AuditEntry>> {
  const adminKeys = useTenantScopedQueryKeys().admin
  return useQuery({
    queryKey: adminKeys.audit(filters),
    queryFn: () => auditApi.list(filters),
    refetchInterval: 30_000,
  })
}

const OBJECT_TYPES = [
  'document', 'ledger_entry', 'user', 'group', 'group_member', 'role_binding', 'token', 'task', 'instance', 'definition',
] as const

export default function AuditLogPage() {
  return (
    <AuditIntlProvider>
      <AuditLogPageInner />
    </AuditIntlProvider>
  )
}

function AuditLogPageInner() {
  const intl = useIntl()
  const adminKeys = useTenantScopedQueryKeys().admin
  const access = useAccess()
  const isAllowed = access.can(P.AuditRead)
  const glossary = useGlossary()

  const [actor, setActor] = useState('')
  const [resourceType, setResourceType] = useState('')
  const [resourceId, setResourceId] = useState('')
  const [exporting, setExporting] = useState(false)
  const [exportState, setExportState] = useState<'idle' | 'truncated' | 'failed'>('idle')
  const [from, setFrom] = useState('')
  const [to, setTo] = useState('')
  /** What the two fields say about their text: a day that is not typed yet (the field shows the reason). */
  const [fromProblem, setFromProblem] = useState<string | null>(null)
  const [toProblem, setToProblem] = useState<string | null>(null)
  /** The last day each field held that WAS a day: the list is filtered by it while a day is being typed, so
   *  the page it shows is the last good one and not an older one. */
  const [fromDay, setFromDay] = useState('')
  const [toDay, setToDay] = useState('')
  const [cursorStack, setCursorStack] = useState<string[]>([])
  const [expandedRows, setExpandedRows] = useState<Record<string, boolean>>({})
  const [pageSize, setPageSize] = useState<number>(25)

  // The zone the days of the filter are placed in: the tenant's own, the platform's default when the tenant
  // has set none (the same default the server makes).
  const zone = auditZone(useTenantSettings().data?.timezone)

  // The day the list is filtered by: while a day is being typed, the last day that WAS one (the field holds
  // '' for a text that is not a day yet, and the list keeps the page it has).
  const fromBound = fromProblem ? fromDay : from
  const toBound = toProblem ? toDay : to

  const cursor = cursorStack[cursorStack.length - 1]
  const filters = useMemo<AuditLogFilters>(() => ({
    actor: actor || undefined,
    resource_type: resourceType || undefined,
    resource_id: resourceId.trim() || undefined,
    // The server reads the bounds as instants: the day the person picked is the day of the tenant zone.
    from: fromBound === '' ? undefined : (auditFromInstant(fromBound, zone) ?? undefined),
    to: toBound === '' ? undefined : (auditToInstant(toBound, zone) ?? undefined),
    cursor,
    page_size: pageSize,
  }), [actor, resourceType, resourceId, fromBound, toBound, zone, cursor, pageSize])

  // A half-typed day is not a day: the field says so itself and the list keeps the page it has. A range that
  // runs backwards is refused on the To field. Nothing is asked of the server while either holds.
  const rangeOk = isFilterRangeValid(from, to)
  const validFilters = fromProblem === null && toProblem === null && rangeOk
  const { data, isLoading, isError, error, isFetching, refetch } = useQuery({
    queryKey: adminKeys.audit(filters),
    queryFn: () => auditApi.list(filters),
    enabled: validFilters,
    placeholderData: keepPreviousData,
    refetchInterval: 30_000,
  })

  const usersFilters = { page_size: 200 }
  const usersQuery = useQuery({
    queryKey: adminKeys.users(usersFilters),
    queryFn: () => usersApi.list(usersFilters),
    enabled: isAllowed,
  })
  const users = usersQuery.data?.items ?? []

  const onExport = async () => {
    setExporting(true)
    setExportState('idle')
    try {
      const { blob, truncated } = await auditApi.exportCsv(filters)
      const url = URL.createObjectURL(blob)
      const a = document.createElement('a')
      a.href = url
      a.download = 'audit.csv'
      a.click()
      URL.revokeObjectURL(url)
      setExportState(truncated ? 'truncated' : 'idle')
    } catch {
      setExportState('failed')
    } finally {
      setExporting(false)
    }
  }

  const actionLabel = (action: string): string => {
    const id = `audit.action.${action}`
    return id in intl.messages ? intl.formatMessage({ id }) : action
  }

  const rendererState: RendererState = isLoading ? 'loading' : isError ? classifyError(error) : 'success'

  if (!access.isReady) return <AccessPending access={access} />

  if (!isAllowed) {
    return <Navigate to="/instances" replace />
  }

  const nextCursor = data?.next_cursor
  const hasResults = (data?.items.length ?? 0) > 0

  return (
    <div style={{ padding: '1.5rem', minWidth: 0 }}>
      <div style={{ display: 'flex', alignItems: 'center', gap: '.75rem', marginBottom: '1.25rem' }}>
        <h2 style={{ margin: 0 }}>{intl.formatMessage({ id: 'audit.title' })}</h2>
        {isFetching && <span style={{ fontSize: 'var(--text-xs)', color: 'var(--color-info-dark)' }}>{intl.formatMessage({ id: 'audit.refreshing' })}</span>}
        <span style={{ marginLeft: 'auto' }}>
          <Button variant="secondary" size="sm" disabled={!validFilters || exporting} onClick={() => { void onExport() }}>
            {intl.formatMessage({ id: exporting ? 'audit.exporting' : 'audit.export' })}
          </Button>
        </span>
      </div>

      {exportState === 'truncated' && (
        <div role="status" style={{ marginBottom: '1rem', color: 'var(--color-warning-text)' }}>{intl.formatMessage({ id: 'audit.export.truncated' })}</div>
      )}
      {exportState === 'failed' && (
        <div role="alert" style={{ marginBottom: '1rem', color: 'var(--danger)' }}>{intl.formatMessage({ id: 'audit.export.failed' })}</div>
      )}

      {/* The filters of the log stand in the shared toolbar: every one of them is a shared control with a
          visible label, so the controls of the row share their top edge and stand at one height (the rule of
          the shared filter bar, T-5111). The range of the log is two DAYS, typed in the shared date field: the
          person writes the day in the format of the UI language (DD-MM-YYYY in ru and kk), not an ISO instant
          from memory (GUI audit F15). The field gives the day back as ISO and says by itself what is wrong
          with a half-typed one. */}
      <div className="audit-filters" style={{ marginBottom: '1rem' }}>
        <FilterBar>
          <Select
            label={intl.formatMessage({ id: 'audit.filter.user' })}
            value={actor}
            onChange={(v) => { setActor(v); setCursorStack([]) }}
            options={users.map((u) => ({ value: u.id, label: u.display_name || u.username }))}
            placeholder={intl.formatMessage({ id: 'audit.filter.anyUser' })}
            width="s"
          />
          <Select
            label={intl.formatMessage({ id: 'audit.filter.type' })}
            value={resourceType}
            onChange={(v) => { setResourceType(v); setCursorStack([]) }}
            options={OBJECT_TYPES.map((t) => ({ value: t, label: t }))}
            placeholder={intl.formatMessage({ id: 'audit.filter.anyType' })}
            width="s"
          />
          <Field label={intl.formatMessage({ id: 'audit.filter.objectId' })} width="s">
            <input
              value={resourceId}
              onChange={(e) => { setResourceId(e.target.value); setCursorStack([]) }}
            />
          </Field>
          <DateField
            label={intl.formatMessage({ id: 'audit.filter.fromLabel' })}
            value={from}
            onChange={(v) => { setFrom(v); if (v !== '') setFromDay(v); setCursorStack([]) }}
            onProblem={(p) => { setFromProblem(p); if (p === null) setFromDay('') }}
            optional
            data-testid="audit-filter-from"
          />
          <DateField
            label={intl.formatMessage({ id: 'audit.filter.toLabel' })}
            value={to}
            onChange={(v) => { setTo(v); if (v !== '') setToDay(v); setCursorStack([]) }}
            onProblem={(p) => { setToProblem(p); if (p === null) setToDay('') }}
            error={!rangeOk ? intl.formatMessage({ id: 'audit.filter.rangeError' }) : undefined}
            optional
            data-testid="audit-filter-to"
          />
          <Select
            label={glossary['pager.itemsPerPage']}
            value={String(pageSize)}
            onChange={(v) => { setPageSize(Number(v)); setCursorStack([]) }}
            options={[25, 50, 100].map((n) => ({ value: String(n), label: intl.formatMessage({ id: 'audit.filter.pageSize' }, { n }) }))}
            width="s"
          />
        </FilterBar>
      </div>

      <QueryStateBoundary
        state={rendererState}
        onRetry={() => { void refetch() }}
        rateLimitRetryAfter={
          rendererState === 'rate-limit'
            ? getRetryAfterSeconds(error)
            : undefined
        }
        columns={[{ widthPercent: 5 }, { widthPercent: 20 }, { widthPercent: 20 }, { widthPercent: 25 }, { widthPercent: 20 }, { widthPercent: 10 }]}
      >
        {validFilters && !hasResults && (
          <div style={{ marginBottom: '1rem', color: 'var(--text-secondary)' }}>{intl.formatMessage({ id: 'audit.empty' })}</div>
        )}

      <div style={{ overflowX: 'auto', maxWidth: '100%' }}>
      <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 'var(--text-sm)' }}>
        <thead>
          <tr style={{ background: 'var(--surface-page)', textAlign: 'left' }}>
            <th style={{ padding: '.6rem .8rem' }}></th>
            <th style={{ padding: '.6rem .8rem' }}>{intl.formatMessage({ id: 'audit.col.time' })}</th>
            <th style={{ padding: '.6rem .8rem' }}>{intl.formatMessage({ id: 'audit.col.actor' })}</th>
            <th style={{ padding: '.6rem .8rem' }}>{intl.formatMessage({ id: 'audit.col.action' })}</th>
            <th style={{ padding: '.6rem .8rem' }}>{intl.formatMessage({ id: 'audit.col.object' })}</th>
            <th style={{ padding: '.6rem .8rem' }}>{intl.formatMessage({ id: 'audit.col.ip' })}</th>
          </tr>
        </thead>
        <tbody>
          {(data?.items ?? []).map((e: AuditEntry) => (
            <Fragment key={e.id}>
              <tr key={e.id} style={{ borderBottom: '1px solid var(--border-default)' }}>
                <td style={{ padding: '.5rem .8rem' }}>
                  <Button
                    variant="ghost"
                    size="sm"
                    onClick={() => {
                      setExpandedRows((prev) => ({ ...prev, [e.id]: !prev[e.id] }))
                    }}
                  >
                    {expandedRows[e.id] ? '−' : '+'}
                  </Button>
                </td>
                <td style={{ padding: '.5rem .8rem', color: 'var(--text-secondary)', fontFamily: 'var(--font-mono)', fontSize: 'var(--text-xs)', whiteSpace: 'nowrap' }}>
                  {formatDateTime(e.occurred_at)}
                </td>
                <td style={{ padding: '.5rem .8rem', fontSize: 'var(--text-xs)', fontFamily: 'var(--font-mono)' }}><span title={e.actor_id}>{e.actor_display_name ?? e.actor_id}</span></td>
                <td style={{ padding: '.5rem .8rem', fontFamily: 'var(--font-mono)', fontSize: 'var(--text-xs)', fontWeight: 600 }}>
                  {actionLabel(e.action)}
                  {actionLabel(e.action) !== e.action && <div style={{ fontWeight: 400, color: 'var(--text-secondary)' }}>{e.action}</div>}
                </td>
                <td style={{ padding: '.5rem .8rem', fontSize: 'var(--text-xs)', color: 'var(--text-secondary)' }}>
                  {e.resource_type} / {e.resource_name ?? e.resource_id}
                </td>
                <td style={{ padding: '.5rem .8rem', fontFamily: 'var(--font-mono)', fontSize: 'var(--text-xs)', color: 'var(--text-secondary)' }}>{e.ip_address ?? '—'}</td>
              </tr>
              {expandedRows[e.id] && (
                <tr>
                  <td colSpan={6} style={{ padding: '.6rem .8rem', background: 'var(--surface-page)', borderBottom: '1px solid var(--border-default)' }}>
                    <JsonDiffView before={e.before_state} after={e.after_state} />
                  </td>
                </tr>
              )}
            </Fragment>
          ))}
        </tbody>
      </table>
      </div>

      <div style={{ marginTop: '1rem' }}>
        <PaginationControls
          page={cursorStack.length + 1}
          pageSize={pageSize}
          totalItems={null}
          itemCount={data?.items.length ?? 0}
          hasNextPage={Boolean(nextCursor)}
          onPageChange={(newPage) => {
            if (newPage < cursorStack.length + 1) {
              setCursorStack((prev) => prev.slice(0, -1))
            } else if (nextCursor) {
              setCursorStack((prev) => [...prev, nextCursor])
            }
          }}
        />
      </div>
      </QueryStateBoundary>
    </div>
  )
}
