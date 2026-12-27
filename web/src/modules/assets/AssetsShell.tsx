/** AssetsShell — T-1333 / C13. The shared frame of the asset card screen (page header, loading/error through
 *  QueryStateBoundary), the two list query hooks and the write-error pieces. */
import type { ReactNode } from 'react'
import { keepPreviousData, useInfiniteQuery, useQueries, useQuery, type UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { PageHeader } from '@/components/ui/PageHeader'
import { ProcessBindingStrip } from '@/components/processBindings/ProcessBindingStrip'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS, anyTruncated } from '@/lib/entities/fetchAllRecords'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError, type RendererState } from '@/utils/classifyError'
import type { EntityQueryFilterClause, EntityRecord } from '@/types/api'
import { useDebounce } from '@/hooks/useDebounce'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { ACTIVE_TRUE, DELETED_FALSE, assetsApi, fetchAllRecords, fetchCardsPage, fetchOrgUnits, searchCards } from './assets.api'
import { ASSETS_READ } from './assetsPermissions'
import { MAINTENANCE_MODULE_ID, MAINTENANCE_REQUEST_CREATE } from './maintenanceCardAction'
import type { CardFacts } from './cardActions'
import { assetRegisterApi } from './register/assetRegister.api'
import { assetsQueryKeys } from './assetsQueryKeys'
import { ASSET_CARD, ORG_UNIT, errorMessageId, isActive, reasonOf, textOf, unitName } from './assetsModel'

export interface CardFilters {
  kind: string
  orgUnitId: string
  showRetired: boolean
}

/** What the boundary needs from a query (an infinite query result fits too). */
export type QueryLike = Pick<UseQueryResult<unknown>, 'isError' | 'error' | 'isPending' | 'fetchStatus'> & {
  refetch: () => unknown
  data?: unknown
}

export interface AssetRows {
  rows: EntityRecord[]
  /** the loaded pages, one entry per page of the server (the org unit names are read per page) */
  pages: EntityRecord[][]
  /** the shown rows are not the whole result (more pages, or a search with more matches than one page) */
  truncated: boolean
  searching: boolean
  hasMore: boolean
  loadingMore: boolean
  loadMore: () => void
  queries: QueryLike[]
}

/** The cards matching the server-side filters (kind, department, retired) and the search text. No search: pages of
 *  100 with "Load more". A search term: one server-side search (number and name), first page of each (T-1793).
 *  A filter change keeps the old rows on screen until the new ones arrive. */
export function useAssetRows(filters: CardFilters, search = ''): AssetRows {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const term = useDebounce(search.trim(), 300)
  const searching = term !== ''
  const clauses: EntityQueryFilterClause[] = [
    DELETED_FALSE,
    ...(filters.showRetired ? [] : [ACTIVE_TRUE]),
    ...(filters.kind !== '' ? [{ field: 'kind', op: 'eq' as const, value: filters.kind }] : []),
    ...(filters.orgUnitId !== '' ? [{ field: 'org_unit_id', op: 'eq' as const, value: filters.orgUnitId }] : []),
  ]
  const scope = [filters.showRetired ? 'all' : 'active', filters.kind, filters.orgUnitId].join('|')
  const found = useQuery({
    queryKey: assetsQueryKeys.list(tenantId, ASSET_CARD, `search|${scope}|${term}`),
    queryFn: () => searchCards(ASSET_CARD, clauses, term),
    enabled: searching,
    placeholderData: keepPreviousData,
    retry: false,
  })
  const paged = useInfiniteQuery({
    queryKey: assetsQueryKeys.list(tenantId, ASSET_CARD, `page|${scope}`),
    queryFn: ({ pageParam }) => fetchCardsPage(ASSET_CARD, clauses, pageParam || undefined),
    initialPageParam: '' as string,
    getNextPageParam: (last, _all, lastParam) =>
      last.next_cursor && last.next_cursor !== lastParam ? last.next_cursor : undefined,
    enabled: !searching || found.data === undefined,
    placeholderData: keepPreviousData,
    retry: false,
  })
  // until the first search answer arrives (or when typing starts) the list stays on screen: no skeleton flash
  if (searching && (found.data !== undefined || found.isError)) {
    return {
      rows: found.data?.items ?? [],
      pages: found.data ? [found.data.items] : [],
      truncated: found.data?.truncated ?? false,
      searching,
      hasMore: false,
      loadingMore: false,
      loadMore: () => undefined,
      queries: [found],
    }
  }
  const hasMore = paged.hasNextPage
  return {
    rows: paged.data?.pages.flatMap((p) => p.items) ?? [],
    pages: paged.data?.pages.map((p) => p.items) ?? [],
    truncated: hasMore,
    searching: false,
    hasMore,
    loadingMore: paged.isFetchingNextPage,
    loadMore: () => void paged.fetchNextPage(),
    queries: [paged],
  }
}

/** All departments (retired ones too, so a card of a retired unit still shows the unit's name). */
export function useOrgUnitRows(): UseQueryResult<EntityRecord[]> {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  return useQuery({
    queryKey: assetsQueryKeys.list(tenantId, ORG_UNIT, 'all'),
    queryFn: () => fetchAllRecords(ORG_UNIT, [DELETED_FALSE], 'code'),
    structuralSharing: false, // keeps `truncated` on the list
    retry: false,
  })
}

/** The names of the org units of the loaded card rows: one queryRecords of org_unit per page of cards (the ids of
 *  the page in `record_id in`), not the load-everything loop of the filter's option list (REQ-755 criterion 2).
 *  A unit that cannot be read shows the dash, never its id. */
export function useOrgUnitNames(pages: EntityRecord[][]): (id: string) => string {
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queries = useQueries({
    queries: pages.map((rows) => {
      const ids = [...new Set(rows.map((r) => textOf(r, 'org_unit_id')).filter((id) => id !== ''))].sort()
      return {
        queryKey: assetsQueryKeys.list(tenantId, ORG_UNIT, `ids|${ids.join(',')}`),
        queryFn: () => fetchOrgUnits(ids),
        enabled: ids.length > 0,
        retry: false as const,
      }
    }),
  })
  const names = new Map<string, string>()
  for (const q of queries) for (const unit of q.data ?? []) names.set(unit.record_id, unitName(unit))
  return (id) => names.get(id) ?? ''
}

export function AssetsShell(props: {
  title: string
  eyebrow?: string
  lede?: string
  queries: QueryLike[]
  actions?: ReactNode
  children: ReactNode
}) {
  const intl = useIntl()
  const retry = () => props.queries.forEach((q) => void q.refetch())
  const failed = props.queries.find((q) => q.isError)
  const state: RendererState = failed
    ? classifyError(failed.error)
    : props.queries.some((q) => q.isPending && q.fetchStatus !== 'idle')
      ? 'loading'
      : 'success'
  return (
    <>
      <PageHeader title={props.title} eyebrow={props.eyebrow} lede={props.lede} actions={props.actions} />
      <ProcessBindingStrip keyPrefix="assets_" />
      {state === 'fetch-failure' ? (
        <Banner
          tone="danger"
          action={
            <Button variant="secondary" size="sm" onClick={retry}>
              {intl.formatMessage({ id: 'assets.common.retry' })}
            </Button>
          }
        >
          {intl.formatMessage({ id: 'assets.common.loadFailed' })}
        </Banner>
      ) : (
        <QueryStateBoundary state={state} onRetry={retry}>
          {anyTruncated(props.queries) && <TruncatedNotice messageId="assets.common.truncated" count={MAX_ROWS} />}
          {props.children}
        </QueryStateBoundary>
      )}
    </>
  )
}

/** The text of a failed write (names the fields of record_payload_invalid, no values). */
export function useErrorText(): (error: unknown) => string {
  const intl = useIntl()
  return (error) =>
    intl.formatMessage({ id: errorMessageId(error) }, { fields: (reasonOf(error).fields ?? []).join(', ') })
}

/** The facts the card actions are decided from (docs/assets/card-actions.md): the card's own fields, the lock read
 *  (`held`) and the holder rows. The two reads share the keys of `AssetCardForm` and `AssetCardHolder`, so the panel
 *  costs no extra call. Both need AssetsRead; `enabled` false (a closed row menu) makes no call. */
export function useCardFacts(card: EntityRecord, enabled: boolean): CardFacts {
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const canRead = can(ASSETS_READ)
  const on = enabled && canRead
  const { data: installed } = useInstalledModules()
  const canReport = can(MAINTENANCE_REQUEST_CREATE)
  const id = card.record_id
  const params = { asset: id }
  const lock = useQuery({
    queryKey: assetsQueryKeys.cardLock(tenantId, id),
    queryFn: () => assetsApi.cardLock(id),
    enabled: on,
    retry: false,
  })
  const balances = useQuery({
    queryKey: assetsQueryKeys.balances(tenantId, JSON.stringify(params)),
    queryFn: () => assetRegisterApi.balances(params),
    enabled: on,
    retry: false,
  })
  return {
    active: isActive(card),
    kind: textOf(card, 'kind'),
    held: lock.data?.held,
    rows: balances.data?.rows,
    canRead,
    failed: lock.isError || balances.isError,
    maintenanceInstalled: (installed ?? []).some((m) => m.module_id === MAINTENANCE_MODULE_ID),
    canReport,
  }
}

/** The query of one card by id: `record_id` is a typed column of every entity type. A retired card is found too
 *  (`deleted` filter only). Shared by the `?card=` deep link and the document form started from cards. */
export const cardByIdQuery = (tenantId: string, id: string) => ({
  queryKey: assetsQueryKeys.list(tenantId, ASSET_CARD, `id|${id}`),
  queryFn: async (): Promise<EntityRecord | null> => {
    const page = await fetchCardsPage(ASSET_CARD, [DELETED_FALSE, { field: 'record_id', op: 'eq', value: id }], undefined, 1)
    return page.items[0] ?? null
  },
  retry: false as const,
})

/** One card by id (the `?card=` deep link of "Back to card"). */
export function useCardById(id: string | null, enabled = true): UseQueryResult<EntityRecord | null> {
  const { session } = useAuth()
  return useQuery({ ...cardByIdQuery(session?.tenant_id ?? '', id ?? ''), enabled: enabled && id !== null && id !== '' })
}

/** One query that reads cards by a list of ids (up to 100). Used by DocumentFromCards. */
export const cardsByIdsQuery = (tenantId: string, ids: string[]) => ({
  queryKey: assetsQueryKeys.list(tenantId, ASSET_CARD, `ids|${ids.join(',')}`),
  queryFn: async (): Promise<EntityRecord[]> => {
    if (ids.length === 0) return []
    const page = await fetchCardsPage(ASSET_CARD, [DELETED_FALSE, { field: 'record_id', op: 'in', value: ids }], undefined, ids.length)
    return page.items
  },
  retry: false as const,
})

/** The facts of every chosen card (for the selection bar). Reads lock and balances only when enabled.
 *  Reuses the same query keys as useCardFacts so a card whose menu was opened costs no extra call. */
export function useCardsFacts(cards: EntityRecord[], enabled: boolean): CardFacts[] {
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const canRead = can(ASSETS_READ)
  const on = enabled && canRead
  const { data: installed } = useInstalledModules()
  const canReport = can(MAINTENANCE_REQUEST_CREATE)
  const maintenanceInstalled = (installed ?? []).some((m) => m.module_id === MAINTENANCE_MODULE_ID)
  const lockQs = useQueries({
    queries: cards.map((c) => ({
      queryKey: assetsQueryKeys.cardLock(tenantId, c.record_id),
      queryFn: () => assetsApi.cardLock(c.record_id),
      enabled: on,
      retry: false as const,
    })),
  })
  const balanceQs = useQueries({
    queries: cards.map((c) => ({
      queryKey: assetsQueryKeys.balances(tenantId, JSON.stringify({ asset: c.record_id })),
      queryFn: () => assetRegisterApi.balances({ asset: c.record_id }),
      enabled: on,
      retry: false as const,
    })),
  })
  return cards.map((c, i) => ({
    active: isActive(c),
    kind: textOf(c, 'kind'),
    held: lockQs[i]?.data?.held,
    rows: balanceQs[i]?.data?.rows,
    canRead,
    failed: lockQs[i]?.isError || balanceQs[i]?.isError,
    maintenanceInstalled,
    canReport,
  }))
}
