/** T-1983 — query hooks of the Official forms screen. Mutations refetch the one list on settle (a 409 means stale). */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { officialFormTemplatesApi, type TemplateAction, type TemplateLocale } from '@/api/officialFormTemplates'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'

export function useOfficialFormTemplatesList() {
  const keys = useTenantScopedQueryKeys()
  return useQuery({
    queryKey: keys.officialFormTemplates.list(),
    queryFn: () => officialFormTemplatesApi.list(),
  })
}

export function useUploadOfficialFormTemplate() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (v: { form: string; locale: TemplateLocale; file: File }) =>
      officialFormTemplatesApi.upload(v.form, v.locale, v.file),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.officialFormTemplates.all() }),
  })
}

export function useOfficialFormTemplateTransition() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (v: { id: string; action: TemplateAction; reasonCode: string }) =>
      officialFormTemplatesApi.transition(v.id, v.action, v.reasonCode),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.officialFormTemplates.all() }),
  })
}

/** T-4258 — the names the field picker offers for a form: compiled platform data, never stale. */
export function useOfficialFormFields(form: string) {
  const keys = useTenantScopedQueryKeys()
  return useQuery({
    queryKey: keys.officialFormTemplates.fields(form),
    queryFn: () => officialFormTemplatesApi.fields(form),
    staleTime: Infinity,
  })
}

/** T-4258 — copy the standard form of the company's country as a new draft. */
export function useCopyOfficialFormDefault() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (v: { form: string; locale: TemplateLocale }) => officialFormTemplatesApi.copyDefault(v.form, v.locale),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.officialFormTemplates.all() }),
  })
}
