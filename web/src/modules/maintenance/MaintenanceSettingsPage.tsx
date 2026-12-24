/** MaintenanceSettingsPage — BP-MAINTENANCE-25 (M-6, REQ-914): the company setting of the maintenance module, the
 *  combine mode: how the works of different periods combine on one due date. Read with MaintenanceRead, written
 *  with MaintenancePlanManage; the server stays the authority (this route is the only writer of the key: the
 *  generic module-settings route refuses it). A holder of MaintenanceRead alone reads the mode and cannot write
 *  it. The page is the home of the later settings of the module: the limits of the plan come with the plans. */
import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { useToast } from '@/hooks/useToast'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Radio } from '@/components/ui/Checkbox'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import { maintenanceApi, type CombineMode } from './maintenance.api'
import { MAINTENANCE_PLAN_MANAGE, MAINTENANCE_READ } from './maintenancePermissions'
import { errorMessageId } from './maintenanceModel'

/** The key of the read of the setting (the page's own key: the key file of the module stays untouched). */
const settingsKey = (tenantId: string) => ['maintenance', tenantId, 'settings'] as const

export default function MaintenanceSettingsPage() {
  return (
    <MaintenanceIntlProvider>
      <MaintenanceSettingsScreen />
    </MaintenanceIntlProvider>
  )
}

function MaintenanceSettingsScreen() {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const queryClient = useQueryClient()
  const toast = useToast()

  const canRead = can(MAINTENANCE_READ)
  const canManage = can(MAINTENANCE_PLAN_MANAGE)

  const settings = useQuery({
    queryKey: settingsKey(tenantId),
    queryFn: () => maintenanceApi.getSettings(),
    enabled: canRead,
    retry: false,
  })

  const [mode, setMode] = useState<CombineMode | null>(null)
  const [stored, setStored] = useState<CombineMode | null>(null)

  // The stored mode into the form once; a save sets the form itself.
  useEffect(() => {
    const value = settings.data?.combine_mode
    if (value != null && stored === null) {
      setStored(value)
      setMode(value)
    }
  }, [settings.data, stored])

  const save = useMutation({
    mutationFn: (value: CombineMode) => maintenanceApi.putCombineMode(value),
    onSuccess: (answer) => {
      const value = answer.combine_mode
      setStored(value)
      setMode(value)
      queryClient.setQueryData(settingsKey(tenantId), answer)
      toast.success(t('maintenance.settings.saved'))
    },
  })

  const dirty = mode !== null && stored !== null && mode !== stored
  const status = settings.isPending ? 'loading' : settings.isError ? classifyError(settings.error) : 'success'

  const option = (value: CombineMode, title: string, text: string) => (
    <Radio
      name="combine-mode"
      value={value}
      checked={mode === value}
      disabled={!canManage}
      onChange={() => setMode(value)}
      label={
        <span>
          <strong>{t(title)}</strong>
          <br />
          {t(text)}
        </span>
      }
      data-testid={`settings-mode-${value === 'absorb' ? 'absorb' : 'add-up'}`}
    />
  )

  return (
    <>
      <PageHeader
        eyebrow={t('maintenance.common.eyebrow')}
        title={t('maintenance.settings.title')}
        lede={t('maintenance.settings.lede')}
        pageType="form"
        actions={
          canManage ? (
            <FormActions
              dirty={dirty}
              saving={save.isPending}
              primary={
                <Button
                  variant="primary"
                  size="md"
                  onClick={() => mode != null && save.mutate(mode)}
                  disabled={!dirty || save.isPending}
                  data-testid="settings-save"
                >
                  {t('maintenance.settings.save')}
                </Button>
              }
            />
          ) : undefined
        }
      />
      <QueryStateBoundary state={status} onRetry={() => void settings.refetch()}>
        {mode !== null && (
          <div className="lf-card">
            <div className="lf-card__body">
              {save.isError && (
                <div data-testid="settings-error">
                  <Banner tone="danger">{t(errorMessageId(save.error))}</Banner>
                </div>
              )}
              <div className="lf-form">
                <FormSection title={t('maintenance.settings.combineMode')}>
                  <div
                    className="lf-form"
                    role="radiogroup"
                    aria-label={t('maintenance.settings.combineMode')}
                    data-testid="settings-combine-mode"
                  >
                    {option('absorb', 'maintenance.settings.absorb', 'maintenance.settings.absorbText')}
                    {option('add_up', 'maintenance.settings.addUp', 'maintenance.settings.addUpText')}
                  </div>
                  <p className="lf-hint" data-testid="settings-example">
                    {t('maintenance.settings.example')}
                  </p>
                </FormSection>
                <p className="lf-hint" data-testid="settings-applies-later">
                  {t('maintenance.settings.appliesLater')}
                </p>
              </div>
            </div>
          </div>
        )}
      </QueryStateBoundary>
    </>
  )
}
