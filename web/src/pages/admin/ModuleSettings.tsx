/** ModuleSettings — T-4820. The module settings that moved from the module row to the tenant settings:
 *  the assets count signer role, the longest count freeze, the expiry reminder lead and the HR kinds offered
 *  under "New document". Saved through `PATCH /api/v1/tenant/settings` (flat keys; an empty field sends null,
 *  which clears the key, so the module falls back to its legacy value and then to its default). The server
 *  validates again and its message is shown in the card. Shown by AppearanceSettingsPage. */
import { useState } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { tenantSettingsApi } from '@/api/tenantSettings'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useTenantSettings } from '@/hooks/useTenantSettings'
import { useToast } from '@/hooks/useToast'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { FetchError } from '@/components/ui/FetchError'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { Skeleton } from '@/components/ui/Skeleton'
import { apiErrorText } from '@/pages/me/MySettingsPage'
import { moduleSettingsMessages } from './moduleSettingsMessages'

interface Form {
  role: string
  freeze: string
  lead: string
  kinds: string
}

const KIND = /^[a-z][a-z0-9_]*$/

function whole(text: string, max: number): boolean {
  return /^\d+$/.test(text.trim()) && Number(text) >= 1 && Number(text) <= max
}

function parseKinds(text: string): string[] {
  return text.split(',').map(k => k.trim()).filter(k => k !== '')
}

export function ModuleSettings() {
  const m = moduleSettingsMessages[useUiLocale()]
  const toast = useToast()
  const qc = useQueryClient()
  const keys = useTenantScopedQueryKeys().me
  const settings = useTenantSettings()
  const [draft, setDraft] = useState<Partial<Form>>({})
  const [error, setError] = useState<string | null>(null)

  const d = settings.data
  const stored: Form = {
    role: d?.['assets.count_signer_role'] ?? '',
    freeze: d?.['assets.count_freeze_limit_minutes'] != null ? String(d['assets.count_freeze_limit_minutes']) : '',
    lead: d?.['assets.expiry_lead_days'] != null ? String(d['assets.expiry_lead_days']) : '',
    kinds: (d?.['hr.unlinked_kinds'] ?? []).join(', '),
  }
  const form: Form = { ...stored, ...draft }
  const kinds = parseKinds(form.kinds)
  const problems = {
    role: form.role.trim().length > 128,
    freeze: form.freeze.trim() !== '' && !whole(form.freeze, 5760),
    lead: form.lead.trim() !== '' && !whole(form.lead, 3650),
    kinds: kinds.length > 50 || new Set(kinds).size !== kinds.length || kinds.some(k => !KIND.test(k) || k === 'cancellation'),
  }
  const dirty = (Object.keys(form) as (keyof Form)[]).some(k => form[k] !== stored[k])
  const canSave = dirty && !Object.values(problems).some(Boolean)

  const save = useMutation({
    mutationFn: () =>
      tenantSettingsApi.patchModuleSettings({
        'assets.count_signer_role': form.role.trim() === '' ? null : form.role.trim(),
        'assets.count_freeze_limit_minutes': form.freeze.trim() === '' ? null : Number(form.freeze),
        'assets.expiry_lead_days': form.lead.trim() === '' ? null : Number(form.lead),
        'hr.unlinked_kinds': kinds.length === 0 && stored.kinds === '' ? null : kinds,
      }),
    onSuccess: async () => {
      setError(null)
      setDraft({})
      await qc.invalidateQueries({ queryKey: keys.tenantSettings() })
      toast.success(m.saved)
    },
    onError: err => setError(apiErrorText(err, m.saveError)),
  })

  const set = (patch: Partial<Form>) => setDraft(p => ({ ...p, ...patch }))

  return (
    <div data-testid="module-settings">
      <FormSection title={m.sectionTitle}>
        {settings.isPending ? (
          <div aria-busy="true" aria-label={m.loading}>
            <Skeleton width="60%" />
          </div>
        ) : settings.isError ? (
          <FetchError onRetry={() => void settings.refetch()} />
        ) : (
          <>
            <p className="lf-hint">{m.lede}</p>
            {error && <Banner tone="danger">{error}</Banner>}
            <Field label={m.signerRole} hint={m.signerRoleHint} width="m" optional error={problems.role ? m.signerRoleError : undefined}>
              <input value={form.role} data-testid="module-settings-role" onChange={e => set({ role: e.target.value })} />
            </Field>
            <Field label={m.freeze} mono width="s" optional error={problems.freeze ? m.freezeError : undefined}>
              <input inputMode="numeric" placeholder="120" value={form.freeze} data-testid="module-settings-freeze" onChange={e => set({ freeze: e.target.value })} />
            </Field>
            <Field label={m.leadDays} mono width="s" optional error={problems.lead ? m.leadDaysError : undefined}>
              <input inputMode="numeric" value={form.lead} data-testid="module-settings-lead" onChange={e => set({ lead: e.target.value })} />
            </Field>
            <Field label={m.unlinkedKinds} hint={m.unlinkedKindsHint} width="l" optional error={problems.kinds ? m.unlinkedKindsError : undefined}>
              <input value={form.kinds} data-testid="module-settings-kinds" onChange={e => set({ kinds: e.target.value })} />
            </Field>
            <FormActions
              saving={save.isPending}
              primary={
                <Button variant="primary" loading={save.isPending} disabled={!canSave} onClick={() => save.mutate()} data-testid="module-settings-save">
                  {m.save}
                </Button>
              }
            />
          </>
        )}
      </FormSection>
    </div>
  )
}
