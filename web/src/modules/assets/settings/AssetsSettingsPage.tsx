/** AssetsSettingsPage — T-4249 / BP-ASSETS-19 (A9, D-269). The module flag of the assets module (the signer role, the freeze limit and the expiry lead moved to the company settings, T-4820), for whoever
 *  holds ModulesManage. The PUT replaces the whole map: the page re-reads the latest stored map right before it saves and
 *  overwrites only the keys the user changed. Currency and the storekeeper grants are shown read-only (they have their own
 *  owners). A key the company never set stays absent: the screen writes no default. */
import { useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useToast } from '@/hooks/useToast'
import { useTenantCurrency } from '@/hooks/useTenantCurrency'
import { classifyError } from '@/utils/classifyError'
import type { ApiError } from '@/types/api'
import { AssetsIntlProvider } from '../AssetsIntlProvider'
import { assetsQueryKeys } from '../assetsQueryKeys'
import { assetsSettingsApi, type AssetsSettingsMap } from './assetsSettings.api'
import { buildBody, isDirty, toForm, type SettingsForm } from './assetsSettingsModel'

function SettingsInner() {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const toast = useToast()
  const queryClient = useQueryClient()
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const currency = useTenantCurrency()
  const query = useQuery({ queryKey: assetsQueryKeys.settings(tenantId), queryFn: assetsSettingsApi.get, retry: false })
  const stored: AssetsSettingsMap | null = query.data ? (query.data.settings ?? {}) : null

  const [initial, setInitial] = useState<SettingsForm | null>(null)
  const [form, setForm] = useState<SettingsForm | null>(null)
  const [banner, setBanner] = useState<string | null>(null)
  const [saving, setSaving] = useState(false)

  // Load the stored values into the form once; later re-reads (a save) set the form themselves.
  useEffect(() => {
    if (query.data && initial === null) {
      const f = toForm(query.data.settings ?? {})
      setInitial(f)
      setForm(f)
    }
  }, [query.data, initial])

  const status = query.isPending ? 'loading' : query.isError ? classifyError(query.error) : 'success'
  const notInstalled = query.isError && (query.error as unknown as ApiError | null)?.status === 404
  const dirty = form !== null && initial !== null && isDirty(form, initial)

  const edit = (patch: Partial<SettingsForm>) => {
    setForm((f) => (f ? { ...f, ...patch } : f))
    setBanner(null)
  }

  async function save() {
    if (!form || !initial || saving) return
    setSaving(true)
    setBanner(null)
    try {
      // The latest stored map, so a grant changed meanwhile on Users and groups is not overwritten.
      const fresh = await assetsSettingsApi.get()
      const res = await assetsSettingsApi.put(buildBody(fresh.settings ?? {}, form, initial))
      const next = toForm(res.settings ?? {})
      queryClient.setQueryData(assetsQueryKeys.settings(tenantId), { module_id: 'assets', settings: res.settings ?? {} })
      setInitial(next)
      setForm(next)
      toast.success(t('assets.settings.saved'))
    } catch (err) {
      const e = err as ApiError
      setBanner(e?.status === 422 && e.message ? e.message : t('assets.settings.saveFailed'))
    } finally {
      setSaving(false)
    }
  }

  const grants = stored?.storekeeper_grants ?? []
  const yn = (on: boolean) => t(on ? 'assets.settings.yes' : 'assets.settings.no')
  const effectiveCurrency = currency.code !== '' ? currency.describe(currency.code) : (stored?.currency ?? '')

  return (
    <>
      <PageHeader
        eyebrow={t('assets.page.eyebrow')}
        title={t('assets.settings.title')}
        lede={t('assets.settings.lede')}
        pageType="form"
        actions={
          <FormActions
            dirty={dirty}
            saving={saving}
            primary={
              <Button variant="primary" size="md" onClick={() => void save()} disabled={!dirty || saving || notInstalled} data-testid="settings-save">
                {t('assets.settings.save')}
              </Button>
            }
          />
        }
      />
      {notInstalled ? (
        <div data-testid="settings-not-installed">
          <Banner tone="info">{t('assets.settings.notInstalled')}</Banner>
        </div>
      ) : (
        <QueryStateBoundary state={status} onRetry={() => void query.refetch()}>
          {form && (
            <div className="lf-card" data-testid="settings-form">
              <div className="lf-card__body">
                {banner && <Banner tone="danger">{banner}</Banner>}
                <div className="lf-form">
                <FormSection title={t('assets.settings.counts')}>
                <Checkbox
                  label={t('assets.settings.countEnabled')}
                  checked={form.countEnabled}
                  onChange={(on) => edit({ countEnabled: on })}
                  data-testid="settings-count-enabled"
                />
                </FormSection>
                <FormSection title={t('assets.settings.elsewhere')}>
                <dl className="lf-dl">
                  <dt>{t('assets.settings.currency')}</dt>
                  <dd className="mono" data-testid="settings-currency">{effectiveCurrency}</dd>
                </dl>
                <p className="lf-hint">
                  {t('assets.settings.currencyText')}{' '}
                  {can('CurrenciesManage') && <Link to="/admin/currencies">{t('assets.settings.currencyLink')}</Link>}
                </p>
                <dl className="lf-dl">
                  <dt>{t('assets.settings.grants')}</dt>
                  <dd data-testid="settings-grants">
                    {t('assets.settings.grantRead')}: {yn(grants.includes('AssetsRead'))}; {t('assets.settings.grantPost')}: {yn(grants.includes('AssetsPost'))}
                  </dd>
                </dl>
                <p className="lf-hint">
                  {t('assets.settings.grantsText')}{' '}
                  {can('UsersGroupsRolesManage') && <Link to="/admin/groups">{t('assets.settings.grantsLink')}</Link>}
                </p>
                </FormSection>
                </div>
              </div>
            </div>
          )}
        </QueryStateBoundary>
      )}
    </>
  )
}

export default function AssetsSettingsPage() {
  return (
    <AssetsIntlProvider>
      <SettingsInner />
    </AssetsIntlProvider>
  )
}
