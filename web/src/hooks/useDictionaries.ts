/** useDictionaries — the query hooks of the reference dictionaries (slice 2, T-4774): the active values of one
 *  dictionary, one value by code (a hidden value stays readable), the full list for the admin screen and the
 *  two writes. Under `web/src/hooks/` so the `missing-query-state-boundary` guard accepts the `useQuery` calls. */
import { useMutation, useQueries, useQuery, useQueryClient } from '@tanstack/react-query'
import {
  dictionariesApi,
  dictionaryValueName,
  type DictionaryCreateBody,
  type DictionaryValue,
  type DictionaryUpdateBody,
} from '@/api/dictionaries'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useUiLocale } from '@/i18n/uiLocaleStore'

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

/** A code of a value of a platform dictionary, with the dictionary it belongs to. */
export interface DictionaryCode {
  dictionary: string
  code: string
}

/**
 * The name of a value of the platform dictionaries, by code, in the language of the screen (T-5085).
 *
 * A record that stores the CODE of a value (the HR card stores the code of the citizenship, of the kind of
 * the identity document, of its issuer and of the education) shows the NAME of that code. The name comes
 * from the ACTIVE list of the dictionary; a code the active list does not hold (a value the tenant
 * deactivated later) is read one by one, because the server keeps a hidden value readable. A code no
 * dictionary holds at all (an old free-text value) has no name: the caller shows the code as it is, because
 * nothing is invented.
 *
 * `pairs` are the codes the screen shows; the lists of the four dictionaries of the card are read once.
 */
export function useDictionaryNameFinder(pairs: DictionaryCode[]): (dictionary: string, code: string) => string | undefined {
  const locale = useUiLocale()
  const keys = useTenantScopedQueryKeys()
  const countries = useDictionaryValues('countries')
  const documents = useDictionaryValues('legal_document_types')
  const organizations = useDictionaryValues('state_organizations')
  const education = useDictionaryValues('education_levels')

  const lists: Record<string, DictionaryValue[]> = {
    countries: countries.data?.items ?? [],
    legal_document_types: documents.data?.items ?? [],
    state_organizations: organizations.data?.items ?? [],
    education_levels: education.data?.items ?? [],
  }
  const loaded: Record<string, boolean> = {
    countries: countries.isSuccess,
    legal_document_types: documents.isSuccess,
    state_organizations: organizations.isSuccess,
    education_levels: education.isSuccess,
  }

  // The codes the active lists do not hold: the server keeps a hidden value readable, so ask it for them.
  // The question comes only after the list of that dictionary has arrived, so a code the list holds is never
  // asked for a second time.
  const missing = pairs.filter(
    p => p.code !== '' && loaded[p.dictionary] && !lists[p.dictionary]?.some(v => v.code === p.code),
  )
  const hidden = useQueries({
    queries: missing.map(p => ({
      queryKey: keys.dictionaries.value(p.dictionary, p.code),
      queryFn: () => dictionariesApi.get(p.dictionary, p.code),
      retry: false,
    })),
  })

  return (dictionary, code) => {
    const found = lists[dictionary]?.find(v => v.code === code)
    if (found) return dictionaryValueName(found, locale)
    const index = missing.findIndex(p => p.dictionary === dictionary && p.code === code)
    const value = index >= 0 ? hidden[index]?.data : undefined
    return value ? dictionaryValueName(value, locale) : undefined
  }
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
