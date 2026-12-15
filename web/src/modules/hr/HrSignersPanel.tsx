/** HrSignersPanel — HR slice H1, build row W3 (design `docs/bp/hr/h1-module-shell.md` sections 4.4 and 5;
 *  BP-HR-04).
 *
 *  The Company signer: the Director whose name the orders of the company print. The panel keeps the signer
 *  periods of ONE company — the legal-entity record it belongs to — and naming a signer from a date closes
 *  the open period of that company the day before; the server does both in one write
 *  (`Letflow.Modules.Hr.Signers`, row B5).
 *
 *  It is a PANEL and not a screen of its own (owner rule of 15 Dec 2026): the Company signer is a setting
 *  of the company, so it hangs on the legal-entity record as its tab `Signers`. The host screen (the org
 *  module) shows the tab only when the `hr` module is installed and the caller holds `HrAccess`; the panel
 *  brings its own message catalogue with it, so the org module imports no HR code.
 *
 *  The guard is the HR permission `HrAccess`, which a user holds through the Chief HR Officer list
 *  (the per-user list of the `hr` module's tenant row, row B2). The server refuses every call of a
 *  caller without it, so the panel never shows data it may not show.
 *
 *  States: loading, load error with a retry, the periods of the company, the empty state (this company
 *  has no signer yet), the form, the refusal of the save and the saved period.
 */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useToast } from '@/hooks/useToast'
import type { RendererState } from '@/utils/classifyError'
import { hrApi } from './hr.api'
import { HrIntlProvider } from './hrMessages'

/** The refusal the server names in the problem detail (`signer_period_overlap`, `field_invalid`, ...). */
function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: string } } | null | undefined
  if (e?.status === 403) return 'hr.signers.refusal.forbidden'
  if (e?.status === 404) return 'hr.signers.refusal.company'
  const detail = e?.details?.detail
  if (detail === 'signer_period_overlap') return 'hr.signers.refusal.overlap'
  if (detail === 'legal_entity_not_found' || detail === 'legal_entity_inactive') {
    return 'hr.signers.refusal.company'
  }
  if (detail === 'field_invalid' || detail === 'field_not_allowed') return 'hr.signers.refusal.fields'
  return 'hr.signers.refusal.failed'
}

function HrSignersPanelInner({ recordId }: { recordId: string }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const keys = useTenantScopedQueryKeys()
  const queryClient = useQueryClient()

  const [name, setName] = useState('')
  const [title, setTitle] = useState('')
  const [from, setFrom] = useState('')

  // The periods of THIS company: the key carries the company, so another company of the tenant never
  // shows the periods of the company picked before.
  const periods = useQuery({
    queryKey: keys.hr.signers(recordId),
    queryFn: () => hrApi.signers(recordId),
    retry: false,
  })

  const save = useMutation({
    mutationFn: () =>
      hrApi.createSigner({
        legal_entity_id: recordId,
        name: name.trim(),
        title: title.trim(),
        valid_from: from,
      }),
    onSuccess: () => {
      setName('')
      setTitle('')
      setFrom('')
      toast.success(t('hr.signers.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.hr.signers(recordId) })
    },
  })

  // The fields that are still empty. The save is disabled while one of them is, and the hint under
  // the button names them (a disabled button says why it is disabled); the button points at the hint
  // so that the reason reaches the assistive tech as well.
  const missing = [
    name.trim() === '' ? t('hr.signers.field.name') : null,
    title.trim() === '' ? t('hr.signers.field.title') : null,
    from === '' ? t('hr.signers.field.from') : null,
  ].filter((field): field is string => field !== null)
  const complete = missing.length === 0

  const status = (periods.error as { status?: number } | null | undefined)?.status
  const state: RendererState = periods.isLoading
    ? 'loading'
    : status === 401 || status === 403
      ? 'permission-denied'
      : 'success'
  // The table is drawn only when there is something to show. A failed load of the periods (the banner
  // with its retry above) leaves the table out: an empty table would say that the company has no
  // signer, and the screen does not know that.
  const noTable = periods.isError

  return (
    <QueryStateBoundary state={state} onRetry={() => void periods.refetch()}>
      {periods.isError && (
        <Banner
          tone="danger"
          action={
            <Button variant="secondary" size="sm" onClick={() => void periods.refetch()}>
              {t('hr.signers.retry')}
            </Button>
          }
        >
          {t('hr.signers.loadError')}
        </Banner>
      )}

      <section className="lf-card" aria-labelledby="hr-signers-list-title">
        <div className="lf-card__head">
          <h3 className="lf-card__title" id="hr-signers-list-title">
            {t('hr.signers.listTitle')}
          </h3>
        </div>
        <div className="lf-card__body lf-form">
          {!noTable && (
            <DataTable
              data={periods.data?.items ?? []}
              getRowId={(row) => row.record_id}
              emptyMessage={t('hr.signers.empty.title')}
              emptyText={t('hr.signers.empty.text')}
              columns={[
                { key: 'name', label: t('hr.signers.column.name'), render: (row) => row.name },
                { key: 'title', label: t('hr.signers.column.title'), render: (row) => row.title },
                {
                  key: 'valid_from',
                  label: t('hr.signers.column.from'),
                  mono: true,
                  render: (row) => row.valid_from,
                },
                {
                  key: 'valid_to',
                  label: t('hr.signers.column.to'),
                  mono: true,
                  render: (row) => row.valid_to || t('hr.signers.openPeriod'),
                },
              ]}
            />
          )}
        </div>
      </section>

      <section className="lf-card" aria-labelledby="hr-signers-new-title">
        <div className="lf-card__head">
          <h3 className="lf-card__title" id="hr-signers-new-title">
            {t('hr.signers.new.title')}
          </h3>
        </div>
        <div className="lf-card__body lf-form">
          {save.isError && <Banner tone="danger">{t(refusalId(save.error))}</Banner>}
          <Field label={t('hr.signers.field.name')} width="m">
            <input
              name="name"
              value={name}
              maxLength={200}
              onChange={(e) => setName(e.target.value)}
              data-testid="hr-signer-name"
            />
          </Field>
          <Field label={t('hr.signers.field.title')} width="m">
            <input
              name="title"
              value={title}
              maxLength={200}
              onChange={(e) => setTitle(e.target.value)}
              data-testid="hr-signer-title"
            />
          </Field>
          <DateField
            label={t('hr.signers.field.from')}
            value={from}
            onChange={setFrom}
            data-testid="hr-signer-from"
          />
          <div className="lf-btn-row">
            <Button
              variant="primary"
              onClick={() => save.mutate()}
              loading={save.isPending}
              disabled={!complete}
              aria-describedby={complete ? undefined : 'hr-signer-save-hint'}
              data-testid="hr-signer-save"
            >
              {t('hr.signers.save')}
            </Button>
            {!complete && (
              <span className="lf-hint" id="hr-signer-save-hint">
                {t('hr.signers.hint.incomplete', { fields: missing.join(', ') })}
              </span>
            )}
          </div>
        </div>
      </section>
    </QueryStateBoundary>
  )
}

/** The panel of the legal-entity record: the periods of that company and the form that names a signer. */
export function HrSignersPanel(props: { recordId: string }) {
  return (
    <HrIntlProvider>
      <HrSignersPanelInner {...props} />
    </HrIntlProvider>
  )
}
