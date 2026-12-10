/** BP-PLATFORM-39 part C — query hooks of the Approval routes screen. */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { approvalRoutesApi, type ApprovalRouteBody } from '@/api/approvalRoutes'
import { usersApi } from '@/api/identity'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'

export function useApprovalRoutesList() {
  const keys = useTenantScopedQueryKeys()
  return useQuery({ queryKey: keys.approvalRoutes.list(), queryFn: () => approvalRoutesApi.list() })
}

export function useSaveApprovalRoute() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (v: { moduleId: string; body: ApprovalRouteBody }) => approvalRoutesApi.put(v.moduleId, v.body),
    // After success and after a failure alike: a 409 means the list is stale.
    onSettled: () => qc.invalidateQueries({ queryKey: keys.approvalRoutes.all() }),
  })
}

export function useApprovalRouteUserSearch(search: string) {
  const keys = useTenantScopedQueryKeys()
  const term = search.trim()
  return useQuery({
    queryKey: keys.approvalRoutes.userSearch(term),
    queryFn: () => usersApi.list({ search: term, status: 'active', page_size: 10 }),
    enabled: term.length >= 2,
  })
}

export function useApprovalRouteUser(id: string | null) {
  const keys = useTenantScopedQueryKeys()
  return useQuery({
    queryKey: keys.approvalRoutes.user(id ?? ''),
    queryFn: () => usersApi.get(id as string),
    enabled: id !== null && id !== '',
    retry: false,
  })
}
