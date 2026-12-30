/** useCountSheet — REQ-822 (K7b). The paged reads of the count sheet and the pickers of the "differs from the book"
 *  values. The keys sit under `assetsQueryKeys.counts`, so every accepted or refused write reloads them. */
import { useEffect } from 'react'
import { useInfiniteQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { assetsQueryKeys } from '../assetsQueryKeys'
import { usePickerState } from '../assetsPickers'
import { assetCountsApi, type CountPage } from './assetCounts.api'

function usePaged<T>(key: readonly unknown[], load: (cursor: string) => Promise<CountPage<T>>) {
  const query = useInfiniteQuery({
    queryKey: key,
    queryFn: ({ pageParam }) => load(pageParam),
    initialPageParam: '' as string,
    getNextPageParam: (last: CountPage<T>, _all, lastParam) =>
      last.next_cursor && last.next_cursor !== lastParam ? last.next_cursor : undefined,
    retry: false,
  })
  return { query, rows: (query.data?.pages ?? []).flatMap((p) => p.rows) }
}

/** Loads the further pages of a paged read one after another. `complete` is true only when every page is there: not
 *  while loading, not after a failed page. */
export function useAllPages({ query }: { query: ReturnType<typeof usePaged>['query'] }): boolean {
  const { hasNextPage, isFetchingNextPage, isError, fetchNextPage } = query
  useEffect(() => {
    if (hasNextPage && !isFetchingNextPage && !isError) void fetchNextPage()
  }, [hasNextPage, isFetchingNextPage, isError, fetchNextPage])
  return query.isSuccess && !hasNextPage
}

export function useCountLines(orderId: string) {
  const tenantId = useAuth().session?.tenant_id ?? ''
  return usePaged(assetsQueryKeys.countLines(tenantId, orderId), (cursor) =>
    assetCountsApi.lines(orderId, { limit: '200', ...(cursor ? { cursor } : {}) }),
  )
}

export function useCountEntries(orderId: string) {
  const tenantId = useAuth().session?.tenant_id ?? ''
  return usePaged(assetsQueryKeys.countEntries(tenantId, orderId), (cursor) =>
    assetCountsApi.entries(orderId, { limit: '200', ...(cursor ? { cursor } : {}) }),
  )
}

/** Places and employees to choose an observed value from, with one retry when either list fails to load. */
export function useCountPickers(enabled: boolean) {
  const tenantId = useAuth().session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  const places = usePickerState('location_node', [], enabled)
  const people = usePickerState('org_employee', [], enabled)
  return {
    places: places.options.map((o) => ({ value: o.value, name: o.name ?? o.label, code: o.code })),
    people: people.options.map((o) => ({ value: o.value, name: o.name ?? o.label, code: o.code })),
    failed: places.status === 'error' || people.status === 'error',
    truncated: [places.options, people.options],
    retry: () => void queryClient.invalidateQueries({ queryKey: assetsQueryKeys.optionsAll(tenantId) }),
  }
}

export type CountPickers = ReturnType<typeof useCountPickers>
