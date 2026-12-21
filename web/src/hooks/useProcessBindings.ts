/** Process binding B8 (T-4881) — query hooks of the bind/unbind screens (the queries live here, not in a page). */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { processBindingsApi, type ProcessBindingBody } from '@/api/processBindings'
import { definitionsApi } from '@/api/definitions'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'

/** The tenant's bound copies. Disabled for a caller without ProcessBindingsManage (the route answers 403). */
export function useProcessBindingsList(enabled = true) {
  const keys = useTenantScopedQueryKeys()
  return useQuery({
    queryKey: keys.processBindings.list(),
    queryFn: () => processBindingsApi.list(),
    enabled,
    retry: false,
  })
}

/** The module's standard process (the active definition of that key), read for its version. */
export function useStandardProcess(standardKey: string | null) {
  const keys = useTenantScopedQueryKeys()
  return useQuery({
    queryKey: keys.processBindings.standard(standardKey ?? ''),
    queryFn: () => definitionsApi.getActive(standardKey as string),
    enabled: standardKey !== null && standardKey !== '',
    retry: false,
  })
}

export function useBindProcess() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (v: { standardKey: string; body: ProcessBindingBody }) => processBindingsApi.bind(v.standardKey, v.body),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.processBindings.all() }),
  })
}

export function useUnbindProcess() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (standardKey: string) => processBindingsApi.unbind(standardKey),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.processBindings.all() }),
  })
}
