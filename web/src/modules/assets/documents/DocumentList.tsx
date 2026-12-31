/** DocumentList — T-1334 / C14. The list pane of the asset document workspace (`lf-doc__list`): filters kind, state and
 *  department (the only keys the list route takes), one button per document (number, state, kind, date, department),
 *  Load more, and the loading, empty and error states. The selected document is marked `aria-current`; a click opens
 *  it in the panel beside the list, which stays mounted. Times in the tenant time zone. Creating a document is the header's New
 *  menu (T-1953, page-header-actions.md R2), not a control of this pane. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Link, useNavigate } from 'react-router-dom'
import { useInfiniteQuery } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { FilterBar } from '@/components/ui/FilterBar'
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { Skeleton } from '@/components/ui/Skeleton'
import { StatusPill } from '@/components/ui/StatusPill'
import { ASSETS_CARD_WRITE } from '../assetsPermissions'
import { assetsQueryKeys } from '../assetsQueryKeys'
import { useNames } from '../assetsNames'
import { usePickerOptions, anyPickerTruncated, refOptions } from '../assetsPickers'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { LoadMore, RegisterError } from '../register/RegisterShell'
import { assetDocumentsApi, type AssetDocumentsPageBody } from './assetDocuments.api'
import { DOC_KINDS, DOC_STATES, formatEventTime } from './documentsModel'
import { documentStateTone as stateTone } from '@/lib/documentStateTone'

interface Filters {
  kind: string
  state: string
  org_unit_id: string
}
const EMPTY: Filters = { kind: '', state: '', org_unit_id: '' }
export const DOCUMENTS_PATH = '/admin/assets/documents'

export function DocumentList({ selectedId }: { selectedId: string | undefined }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { session } = useAuth()
  const navigate = useNavigate()
  const { can } = useAccess()
  const tenantId = session?.tenant_id ?? ''
  const [filters, setFilters] = useState<Filters>(EMPTY)
  const patch = (p: Partial<Filters>) => setFilters((f) => ({ ...f, ...p }))
  const orgUnits = usePickerOptions('org_unit')

  const params = Object.fromEntries(Object.entries(filters).filter(([, v]) => v !== ''))
  const query = useInfiniteQuery({
    queryKey: assetsQueryKeys.documents(tenantId, JSON.stringify(params)),
    queryFn: ({ pageParam }) => assetDocumentsApi.list({ ...params, ...(pageParam ? { cursor: pageParam } : {}) }),
    initialPageParam: '' as string,
    getNextPageParam: (last: AssetDocumentsPageBody, _all, lastParam) =>
      last.next_cursor && last.next_cursor !== lastParam ? last.next_cursor : undefined,
    retry: false,
  })
  const pages = query.data?.pages ?? []
  const rows = pages.flatMap((p) => p.rows)
  const name = useNames(pages.map((p) => ({ org_unit: p.rows.map((r) => r.org_unit_id).filter((x): x is string => !!x) })))
  const dash = t('assets.common.dash')
  const known = (list: readonly string[], prefix: string, v: string) => (list.includes(v) ? t(`${prefix}.${v}`) : v)

  return (
    <section className="lf-card lf-doc__list" aria-label={t('assets.doc.title')} data-testid="document-list">
      {anyPickerTruncated(orgUnits) && <TruncatedNotice messageId="assets.pickers.truncated" count={MAX_ROWS} />}
      {/* T-5428: the filters of the list stand in the shared bar (platform rule 20 and rule 29c):
          on a phone every control but the search stands behind one button "Filters (2)". */}
      <FilterBar
        testId="asset-documents-filters"
        activeCount={Object.values(filters).filter((value) => value !== '').length}
        onClear={() => setFilters(EMPTY)}
        labels={{ clear: t('assets.common.clear') }}
      >
        <Select
          label={t('assets.doc.col.kind')}
          value={filters.kind}
          onChange={(kind) => patch({ kind })}
          options={DOC_KINDS.map((k) => ({ value: k, label: t(`assets.doc.kind.${k}`) }))}
          placeholder={t('assets.reg.all')}
        />
        <Select
          label={t('assets.doc.col.state')}
          value={filters.state}
          onChange={(state) => patch({ state })}
          options={DOC_STATES.map((k) => ({ value: k, label: t(`assets.doc.state.${k}`) }))}
          placeholder={t('assets.reg.all')}
        />
        <RefPicker
          data-testid="asset-documents-filter-org-unit"
          label={t('assets.reg.col.orgUnit')}
          value={filters.org_unit_id}
          onChange={(v) => patch({ org_unit_id: v ?? '' })}
          options={[{ value: '', name: t('assets.reg.all') }, ...refOptions(orgUnits)]}
          display="codeName"
        />
      </FilterBar>
      {/* The count of the rows carries its word ("Found: 4"), not a bare number (T-5428). */}
      <div className="lf-doc__tools">
        <div className="lf-btn-row lf-btn-row--between">
          <span className="caption lf-faint" data-testid="document-list-count">
            {intl.formatMessage({ id: 'assets.doc.list.found' }, { count: rows.length })}
          </span>
        </div>
      </div>
      {query.isError ? (
        <RegisterError error={query.error} onRetry={() => void query.refetch()} />
      ) : query.isPending ? (
        <div className="lf-doc__items" aria-busy="true" aria-label={t('assets.reg.loading')} data-testid="document-list-loading">
          {[0, 1, 2, 3, 4].map((i) => (
            <div key={i} className="lf-doc__item">
              <Skeleton width="70%" />
              <Skeleton width="45%" />
            </div>
          ))}
        </div>
      ) : rows.length === 0 ? (
        <div className="lf-doc__empty">
          <div className="lf-empty">
            <p className="lf-empty__title">{t('assets.doc.empty')}</p>
            {Object.keys(params).length === 0 ? (
              <>
                <p className="lf-empty__text" data-testid="empty-first">{t('assets.doc.emptyFirst')}</p>
                {can(ASSETS_CARD_WRITE) && <Link to="/admin/assets/cards">{t('assets.doc.noCards.link')}</Link>}
              </>
            ) : (
              <p className="lf-empty__text">{t('assets.doc.emptyText')}</p>
            )}
          </div>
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
                      <span className={r.number ? 'lf-doc__num' : 'lf-doc__num is-draft'}>{r.number ?? t('assets.doc.draftMark')}</span>
                      <StatusPill tone={tone.tone} glyph={tone.glyph}>
                        {known(DOC_STATES, 'assets.doc.state', r.state)}
                      </StatusPill>
                    </span>
                    <span className="lf-doc__item-sub">
                      <span>{known(DOC_KINDS, 'assets.doc.kind', r.kind)}</span>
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
