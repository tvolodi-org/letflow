/** useDictionaries — the query hooks of the reference dictionaries (slice 2, T-4774): the active values of one
 *  dictionary, one value by code (a hidden value stays readable), the full list for the admin screen and the
 *  two writes. Under `web/src/hooks/` so the `missing-query-state-boundary` guard accepts the `useQuery` calls. */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import {
  dictionariesApi,
  type DictionaryCreateBody,
  type DictionaryUpdateBody,
} from '@/api/dictionaries'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'

/** The values of a dictionary. `all` adds the hidden ones and needs TenantSettingsManage. */
export function useDictionaryValues(dictionary: string, all = false) {
  const keys = useTenantScopedQueryKeys()
  return useQuery({
    queryKey: keys.dictionaries.list(dictionary, all),
    queryFn: () => dictionariesApi.list(dictionary, all),
  })
}

/** One value by code; used for a value the active list no longer holds (hidden) or never held. */
export function useDictionaryValue(dictionary: string, code: string | null, enabled = true) {
  const keys = useTenantScopedQueryKeys()
  return useQuery({
    queryKey: keys.dictionaries.value(dictionary, code ?? ''),
    queryFn: () => dictionariesApi.get(dictionary, code ?? ''),
    enabled: enabled && !!code,
    retry: false,
  })
}

/** Which module fields use the dictionary (the "Used by" panel, T-4788). */
export function useDictionaryUsage(dictionary: string) {
  const keys = useTenantScopedQueryKeys()
  return useQuery({
    queryKey: keys.dictionaries.usage(dictionary),
    queryFn: () => dictionariesApi.usage(dictionary),
  })
}

export function useCreateDictionaryValue(dictionary: string) {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (body: DictionaryCreateBody) => dictionariesApi.create(dictionary, body),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.dictionaries.all() }),
  })
}

export function useUpdateDictionaryValue(dictionary: string) {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (input: { code: string; body: DictionaryUpdateBody }) =>
      dictionariesApi.update(dictionary, input.code, input.body),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.dictionaries.all() }),
  })
}
