/** MaintenancePlanLimitsSection — BP-MAINTENANCE-26 (M-7 B, REQ-916): the caps of the plan engine. The horizon
 *  (how far ahead the plan makes its orders), the cap of one class and the cap of the whole tenant in one run.
 *  They are settings of the module, not rules (D-269): the stored map of the generic route of the tenant
 *  modules, whose PUT replaces the WHOLE map. The screen reads the map, changes the three keys and sends every
 *  key back; the key `combine_mode` is written by the module itself and the route refuses a change of it (422),
 *  so it is not sent: an omitted key keeps its stored value. An unset value reads as its default — the defaults and the ranges below are the
 *  server's own (`Letflow.Modules.Maintenance.Settings.plan_settings/1` and the `settings_schema` of the
 *  module manifest).
 *
 *  The section belongs to a holder of ModulesManage (the atom of the tenant modules route, which owns the
 *  route): nobody else sees it and the map is not read for them. The server stays the authority: the ranges
 *  below only save a round trip, and a refusal of the server is shown in its own words. */
import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { useToast } from '@/hooks/useToast'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import type { ApiError } from '@/types/api'
import { getModuleSettings, putModuleSettings, type MaintenanceSettingsMap } from './maintenance.api'
import { MODULES_MANAGE } from './maintenancePermissions'
import { errorMessageId } from './maintenanceModel'

/** The three caps of the plan engine: the key of the settings map, the range of the schema of the module and
 *  the default an unset (or unreadable) value reads as. The server keeps its own copy of the same three
 *  numbers (`plan_settings/1`); these are the same ones. */
const LIMITS = [
  { id: 'horizon', key: 'plan_horizon_days', label: 'maintenance.plans.limits.horizon', min: 1, max: 365, def: 30 },
  {
    id: 'cap-per-class',
    key: 'plan_cap_per_class',
    label: 'maintenance.plans.limits.capPerClass',
    min: 1,
    max: 1000,
    def: 20,
  },
  { id: 'cap-per-run', key: 'plan_cap_per_run', label: 'maintenance.plans.limits.capPerRun', min: 1, max: 5000, def: 100 },
] as const

type LimitKey = (typeof LIMITS)[number]['key']

/** The key of the read of the settings map (the section's own key: the key file of the module stays untouched). */
const limitsKey = (tenantId: string) => ['maintenance', tenantId, 'plan-limits'] as const

/** The value of a limit as the screen shows it: the stored one, or the default when it is unset, unreadable or
 *  out of the range of the schema (the server reads it the same way). */
function limitValue(settings: MaintenanceSettingsMap, limit: (typeof LIMITS)[number]): number {
  const stored = settings[limit.key]
  return typeof stored === 'number' && stored >= limit.min && stored <= limit.max ? stored : limit.def
}

/** The form of the section: the three values as they are typed (an empty field stays empty). */
function toForm(settings: MaintenanceSettingsMap): Record<LimitKey, string> {
  const form = {} as Record<LimitKey, string>
  for (const limit of LIMITS) form[limit.key] = String(limitValue(settings, limit))
  return form
}

/** The message id of the refusal of the client for a value of a limit, or null when the value is right. */
function limitError(value: string, limit: (typeof LIMITS)[number]): string | null {
  const number = Number(value)
  if (!Number.isInteger(number) || number < limit.min || number > limit.max) {
    return 'maintenance.plans.limits.rangeError'
  }
  return null
}

/** The words of the server for a refusal of the write (the RFC 9457 problem document keeps its text in
 *  `details.detail`); null when the server named no text and the shared words of the module are used. */
function refusalText(err: unknown): string | null {
  const e = err as ApiError | null | undefined
  const detail = e?.details?.['detail']
  return typeof detail === 'string' && detail !== '' ? detail : null
}

export default function MaintenancePlanLimitsSection() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  const toast = useToast()

  const canManageModules = can(MODULES_MANAGE)

  const settings = useQuery({
    queryKey: limitsKey(tenantId),
    queryFn: () => getModuleSettings(),
    // The map is read for a holder of ModulesManage only: nobody else sees the section.
    enabled: canManageModules,
    retry: false,
  })

  const [form, setForm] = useState<Record<LimitKey, string> | null>(null)
  const [initial, setInitial] = useState<Record<LimitKey, string> | null>(null)
  // The limit whose value the client refused on the last save attempt (null: no refusal).
  const [refused, setRefused] = useState<LimitKey | null>(null)

  // The stored values into the form once; a save sets the form itself.
  useEffect(() => {
    if (settings.data != null && initial === null) {
      const next = toForm(settings.data.settings ?? {})
      setInitial(next)
      setForm(next)
    }
  }, [settings.data, initial])

  const save = useMutation({
    mutationFn: async () => {
      // The latest stored map, so a key changed meanwhile on another screen is not overwritten. The three
      // caps are the only keys this screen owns; every other key of the map goes back untouched. The key
      // `combine_mode` is not sent: the module writes it itself, and an omitted key keeps its stored value.
      const fresh = await getModuleSettings()
      const map: MaintenanceSettingsMap = { ...(fresh.settings ?? {}) }
      delete map['combine_mode']
      for (const limit of LIMITS) map[limit.key] = Number(form?.[limit.key])
      return putModuleSettings(map)
    },
    onSuccess: (answer) => {
      const next = toForm(answer.settings ?? {})
      setInitial(next)
      setForm(next)
      setRefused(null)
      queryClient.setQueryData(limitsKey(tenantId), answer)
      toast.success(t('maintenance.plans.limits.saved'))
    },
  })

  // The holder of the atom alone: nothing of this screen is shown and nothing is read.
  if (!canManageModules) return null

  const dirty =
    form !== null &&
    initial !== null &&
    LIMITS.some((limit) => Number(form[limit.key]) !== Number(initial[limit.key]))
  const status = settings.isPending ? 'loading' : settings.isError ? classifyError(settings.error) : 'success'

  const edit = (key: LimitKey, value: string) => {
    setForm((f) => (f ? { ...f, [key]: value } : f))
  }

  const onSave = () => {
    if (form == null || save.isPending) return
    // The check of the client: the range of the schema, so a value the server would refuse is not sent.
    const bad = LIMITS.find((limit) => limitError(form[limit.key], limit) != null)
    if (bad != null) {
      setRefused(bad.key)
      return
    }
    setRefused(null)
    save.mutate()
  }

  return (
    <QueryStateBoundary state={status} onRetry={() => void settings.refetch()}>
      {form !== null && (
        <div className="lf-card" data-testid="plan-limits">
          <div className="lf-card__body">
            <div className="lf-form">
              <FormSection title={t('maintenance.plans.limits.title')}>
                <p className="lf-hint" data-testid="plan-limits-lede">
                  {t('maintenance.plans.limits.lede')}
                </p>
                {save.isError && (
                  <div data-testid="plan-limits-error">
                    <Banner tone="danger">{refusalText(save.error) ?? t(errorMessageId(save.error))}</Banner>
                  </div>
                )}
                {LIMITS.map((limit) => (
                  <FormRow key={limit.key}>
                    <Field
                      label={t(limit.label)}
                      width="s"
                      hint={`${t('maintenance.plans.limits.range', { min: limit.min, max: limit.max })} · ${t(
                        'maintenance.plans.limits.default',
                        { value: limit.def },
                      )}`}
                      error={
                        refused === limit.key
                          ? t('maintenance.plans.limits.rangeError', { min: limit.min, max: limit.max })
                          : undefined
                      }
                      data-testid={`plan-limits-field-${limit.id}`}
                    >
                      <input
                        type="number"
                        min={limit.min}
                        max={limit.max}
                        value={form[limit.key]}
                        onChange={(e) => edit(limit.key, e.target.value)}
                        data-testid={`plan-limits-${limit.id}`}
                      />
                    </Field>
                  </FormRow>
                ))}
                <p className="lf-hint" data-testid="plan-limits-over-cap">
                  {t('maintenance.plans.limits.overCapNote')}
                </p>
                <div className="lf-form__actions">
                  <Button
                    variant="primary"
                    size="md"
                    onClick={onSave}
                    disabled={!dirty || save.isPending}
                    data-testid="plan-limits-save"
                  >
                    {t('maintenance.plans.limits.save')}
                  </Button>
                </div>
              </FormSection>
            </div>
          </div>
        </div>
      )}
    </QueryStateBoundary>
  )
}
