/** T-3298 — `GET /api/v1/definitions/startable`: the processes the caller may start, for the side menu and the page an
 *  entry opens. Not requested without `InstancesStart` (the server would answer an empty list). */
import { useQuery } from '@tanstack/react-query'
import { definitionsApi } from '@/api/definitions'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { P, useAccess } from '@/auth/access'
import { hasRegisterTenantEntry } from '@/components/layout/startableNav'

export function useStartableEntries() {
  const definitionKeys = useTenantScopedQueryKeys().definitions
  const mayStart = useAccess().can(P.InstancesStart)
  return useQuery({
    queryKey: definitionKeys.startable(),
    queryFn: () => definitionsApi.startable(),
    enabled: mayStart,
  })
}

/** T-3403 — does the server's menu carry the register-tenant entry (the definition v4 writes it)? False while the
 *  list is loading and after a failed read: the caller then keeps the old page and the old nav item (fail safe). */
export function useHasRegisterTenantEntry(): boolean {
  const { data } = useStartableEntries()
  return hasRegisterTenantEntry(data?.items)
}
