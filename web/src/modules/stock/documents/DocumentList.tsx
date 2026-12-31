/** DocumentList — T-1379 (GATE B rework R2). The list pane of the stock document workspace: a search by a part of the
 *  document number and the filters kind, state and department in the shared FilterBar (T-5113), one button per document
 *  (number, state, kind, date, department), Load more, and the loading, empty and error states. The selected document is
 *  marked `aria-current`; a click opens it in the panel beside the list, which stays mounted. Times in the tenant time
 *  zone. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useInfiniteQuery } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Button } from '@/components/ui/Button'
import { EmptyState } from '@/components/ui/EmptyState'
import { Field } from '@/components/ui/Field'
import { FilterBar, type FilterChip } from '@/components/ui/FilterBar'
import { Select } from '@/components/ui/Select'
import { Skeleton } from '@/components/ui/Skeleton'
import { StatusPill } from '@/components/ui/StatusPill'
import { useDebounce } from '@/hooks/useDebounce'
import { LoadMore, RegisterError } from '../register/RegisterShell'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { useNames } from '../register/stockNames'
import { usePickerOptions, anyPickerTruncated } from '../register/stockPickers'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { STOCK_POST } from '../stockPermissions'
import { documentsApi, type DocumentListParams, type DocumentsPageBody } from './documents.api'
import { DISPLAY_STATES, DOC_KINDS, DOC_STATES, formatEventTime } from './documentsModel'
import { documentStateTone as stateTone } from '@/lib/documentStateTone'

interface Filters {
  kind: string
  state: string
  org_unit_id: string
}
const EMPTY: Filters = { kind: '', state: '', org_unit_id: '' }
/** The search waits for the typing to stop before it enters the query: one request, not one per keystroke. */
const SEARCH_DEBOUNCE_MS = 300
/** The server takes a part of the number of at most 40 characters (the input cuts the text there). */
const SEARCH_MAX_LENGTH = 40
export const DOCUMENTS_PATH = '/admin/stock/documents'

export function DocumentList({ selectedId }: { selectedId: string | undefined }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { session } = useAuth()
  const { can } = useAccess()
  const navigate = useNavigate()
  const tenantId = session?.tenant_id ?? ''
  const [filters, setFilters] = useState<Filters>(EMPTY)
  const [searchText, setSearchText] = useState('')
  const patch = (p: Partial<Filters>) => setFilters((f) => ({ ...f, ...p }))
  const orgUnits = usePickerOptions('org_unit')
  // The typed text is the user's own; the debounced one is what the query asks the server for.
  const search = useDebounce(searchText, SEARCH_DEBOUNCE_MS)
  const number = search.trim()
  const dash = t('stock.common.dash')
  const known = (list: readonly string[], prefix: string, v: string) => (list.includes(v) ? t(`${prefix}.${v}`) : v)

  const params: DocumentListParams = {}
  if (filters.kind) params.kind = filters.kind
  if (filters.state) params.state = filters.state
  if (filters.org_unit_id) params.org_unit_id = filters.org_unit_id
  if (number) params.number = number

  const query = useInfiniteQuery({
    queryKey: stockQueryKeys.documents(tenantId, JSON.stringify(params)),
    queryFn: ({ pageParam }) => documentsApi.list({ ...params, ...(pageParam ? { cursor: pageParam } : {}) }),
    initialPageParam: '' as string,
    getNextPageParam: (last: DocumentsPageBody, _all, lastParam) =>
      last.next_cursor && last.next_cursor !== lastParam ? last.next_cursor : undefined,
    retry: false,
  })
  const pages = query.data?.pages ?? []
  const rows = pages.flatMap((p) => p.rows)
  const name = useNames(pages.map((p) => ({ org_unit: p.rows.map((r) => r.org_unit_id).filter((x): x is string => !!x) })))
  const canPost = can(STOCK_POST)
  const newDoc = () => navigate(`${DOCUMENTS_PATH}/new`)

  // The chips of the bar: the search first, then the filters. Every chip removes its own filter.
  const chips: FilterChip[] = []
  if (number) chips.push({ id: 'number', label: intl.formatMessage({ id: 'stock.doc.search.chip' }, { text: number }) })
  if (filters.kind) chips.push({ id: 'kind', label: `${t('stock.doc.col.kind')}: ${known(DOC_KINDS, 'stock.doc.kind', filters.kind)}` })
  if (filters.state) chips.push({ id: 'state', label: `${t('stock.doc.col.state')}: ${known(DISPLAY_STATES, 'stock.doc.state', filters.state)}` })
  if (filters.org_unit_id) {
    const unit = orgUnits.find((o) => o.value === filters.org_unit_id)
    chips.push({ id: 'org_unit_id', label: `${t('stock.col.orgUnit')}: ${unit?.label ?? filters.org_unit_id}` })
  }
  const filtered = chips.length > 0
  const clearAll = () => {
    setFilters(EMPTY)
    setSearchText('')
  }
  const removeChip = (id: string) => {
    if (id === 'number') {
      setSearchText('')
      return
    }
    if (id === 'kind') patch({ kind: '' })
    else if (id === 'state') patch({ state: '' })
    else if (id === 'org_unit_id') patch({ org_unit_id: '' })
  }

  return (
    <section className="lf-card lf-doc__list" aria-label={t('stock.doc.title')} data-testid="document-list">
      {anyPickerTruncated(orgUnits) && <TruncatedNotice messageId="stock.pickers.truncated" count={MAX_ROWS} />}
      {/* The filters of the list stand in the shared bar (platform rule 20): the search first, the filters after it,
          the removable chips and the clear action at the end. */}
      <FilterBar
        search={
          <Field label={t('stock.doc.search.label')} width="m">
            <input
              type="search"
              name="filter_number"
              value={searchText}
              maxLength={SEARCH_MAX_LENGTH}
              placeholder={t('stock.doc.search.placeholder')}
              onChange={(e) => setSearchText(e.target.value)}
            />
          </Field>
        }
        activeChips={chips}
        onRemoveChip={removeChip}
        onClear={clearAll}
        labels={{ clear: t('stock.common.clear'), remove: t('stock.common.remove') }}
      >
        <Select
          label={t('stock.doc.col.kind')}
          value={filters.kind}
          onChange={(kind) => patch({ kind })}
          options={DOC_KINDS.map((k) => ({ value: k, label: t(`stock.doc.kind.${k}`) }))}
          placeholder={t('stock.common.all')}
        />
        <Select
          label={t('stock.doc.col.state')}
          value={filters.state}
          onChange={(state) => patch({ state })}
          options={DOC_STATES.map((k) => ({ value: k, label: t(`stock.doc.state.${k}`) }))}
          placeholder={t('stock.common.all')}
        />
        <Select
          label={t('stock.col.orgUnit')}
          value={filters.org_unit_id}
          onChange={(org_unit_id) => patch({ org_unit_id })}
          options={orgUnits}
          placeholder={t('stock.common.all')}
        />
      </FilterBar>
      {/* The count of the rows stands under the bar, in the pane's own block, so it sits on the same
          left edge as the rows of the list. It carries its word ("Found: 4"), not a bare number. */}
      <div className="lf-doc__tools">
        <div className="lf-btn-row lf-btn-row--between">
          <span className="caption lf-faint" data-testid="document-list-count">
            {intl.formatMessage({ id: 'stock.doc.list.found' }, { count: rows.length })}
          </span>
        </div>
      </div>
      {query.isError ? (
        <RegisterError error={query.error} onRetry={() => void query.refetch()} />
      ) : query.isPending ? (
        <div className="lf-doc__items" aria-busy="true" aria-label={t('stock.common.loading')} data-testid="document-list-loading">
          {[0, 1, 2, 3, 4].map((i) => (
            <div key={i} className="lf-doc__item">
              <Skeleton width="70%" />
              <Skeleton width="45%" />
            </div>
          ))}
        </div>
      ) : rows.length === 0 ? (
        <div className="lf-doc__empty">
          {filtered ? (
            <EmptyState
              title={t('stock.doc.emptyFiltered')}
              action={
                <Button variant="secondary" onClick={clearAll} data-testid="document-list-clear">
                  {t('stock.common.clear')}
                </Button>
              }
            />
          ) : (
            <div className="lf-empty">
              <p className="lf-empty__title">{t('stock.doc.empty')}</p>
              <p className="lf-empty__text">{t('stock.doc.emptyText')}</p>
              {canPost && (
                <Button variant="primary" onClick={newDoc}>
                  {t('stock.doc.new')}
                </Button>
              )}
            </div>
          )}
        </div>
      ) : (
        <>
          <ul className="lf-doc__items">
            {rows.map((r) => {
              const tone = stateTone(r.state)
              return (
                <li key={r.id}>
                  <button
                    type="button"
                    className="lf-doc__item"
                    data-testid="document-row"
                    aria-current={r.id === selectedId ? 'true' : undefined}
                    onClick={() => navigate(`${DOCUMENTS_PATH}/${encodeURIComponent(r.id)}`)}
                  >
                    <span className="lf-doc__item-top">
                      <span className={r.number ? 'lf-doc__num' : 'lf-doc__num is-draft'}>{r.number ?? t('stock.doc.draftMark')}</span>
                      <StatusPill tone={tone.tone} glyph={tone.glyph}>
                        {known(DISPLAY_STATES, 'stock.doc.state', r.state)}
                      </StatusPill>
                    </span>
                    <span className="lf-doc__item-sub">
                      <span>{known([...DOC_KINDS, 'quick_count'], 'stock.doc.kind', r.kind)}</span>
                      <span className="lf-faint" aria-hidden="true">·</span>
                      <span className="mono-s">{formatEventTime(r.event_time, intl.locale, dash)}</span>
                    </span>
                    <span className="lf-doc__item-sub">{name('org_unit', r.org_unit_id) || dash}</span>
                  </button>
                </li>
              )
            })}
          </ul>
          <LoadMore visible={query.hasNextPage} loading={query.isFetchingNextPage} onClick={() => void query.fetchNextPage()} />
        </>
      )}
    </section>
  )
}
