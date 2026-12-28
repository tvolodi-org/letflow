/** HrSignersPanel — HR slice H1, build row W3 (design `docs/bp/hr/h1-module-shell.md` sections 4.4 and 5;
 *  BP-HR-04).
 *
 *  The Company signer: the Director whose name the orders of the company print. The panel keeps the signer
 *  periods of ONE company — the legal-entity record it belongs to — and naming a signer from a date closes
 *  the open period of that company the day before; the server does both in one write
 *  (`Letflow.Modules.Hr.Signers`, row B5).
 *
 *  Since REQ-948 (T-5311) the officer also CORRECTS a period: opening a row of the table puts the form in
 *  the edit mode, and the change carries the name, the title and the END of the period (the start of a
 *  period never changes, so it is shown but not editable). A period that an order of the company names is
 *  not changed: a printed order is a snapshot, and the server refuses the change with
 *  `signer_period_in_use`.
 *
 *  The end of the period is a day, or empty (an empty end opens the period again). A day that does
 *  not exist is not sent: the panel keeps the state of the field, the field names the reason under
 *  itself and the save stays disabled, so a bad day never reaches the server as an empty end.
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
 *  has no signer yet), the form (add and edit), the refusal of the save and the saved period. A saved
 *  change keeps the period it changed selected: the row keeps its highlight and the form keeps the
 *  values that were written (the owner checklist item 4 of 14 Nov 2026).
 */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useHrQueryKeys } from './hrQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useToast } from '@/hooks/useToast'
import type { RendererState } from '@/utils/classifyError'
import { hrApi, type HrSignerPeriod } from './hr.api'
import { HrIntlProvider } from './hrMessages'

/** The refusal the server names in the problem detail (`signer_period_overlap`, `field_invalid`, ...).
 *  The 404 of the two calls is not the same word: the add refuses a company that is not a company of this
 *  tenant, the change refuses an id that is not a period of this tenant. */
function refusalId(err: unknown, notFound: string): string {
  const e = err as { status?: number; details?: { detail?: string } } | null | undefined
  if (e?.status === 403) return 'hr.signers.refusal.forbidden'
  if (e?.status === 404) return notFound
  const detail = e?.details?.detail
  if (detail === 'signer_period_overlap') return 'hr.signers.refusal.overlap'
  if (detail === 'signer_period_in_use') return 'hr.signers.refusal.in_use'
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
  const keys = useHrQueryKeys()
  const queryClient = useQueryClient()

  // The period the officer is changing; `null` is the add mode.
  const [editing, setEditing] = useState<HrSignerPeriod | null>(null)
  const [name, setName] = useState('')
  const [title, setTitle] = useState('')
  const [from, setFrom] = useState('')
  const [to, setTo] = useState('')
  // The state of the end-of-period field: a text that is not a day (a half-typed day, a day that
  // does not exist). The panel refuses to send while the field is in that state: an EMPTY end
  // opens the period again (the server reads it that way), so a day that does not exist sent as
  // an empty end would reopen the period behind the officer's back. The field names the reason
  // under itself; the panel only has to know that it may not send.
  const [toProblem, setToProblem] = useState<string | null>(null)

  // The periods of THIS company: the key carries the company, so another company of the tenant never
  // shows the periods of the company picked before.
  const periods = useQuery({
    queryKey: keys.signers(recordId),
    queryFn: () => hrApi.signers(recordId),
    retry: false,
  })

  const clear = () => {
    setEditing(null)
    setName('')
    setTitle('')
    setFrom('')
    setTo('')
    setToProblem(null)
  }

  const save = useMutation({
    mutationFn: () =>
      hrApi.createSigner({
        legal_entity_id: recordId,
        name: name.trim(),
        title: title.trim(),
        valid_from: from,
      }),
    onSuccess: () => {
      clear()
      toast.success(t('hr.signers.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.signers(recordId) })
    },
  })

  // The change of a period: the name, the title and the end of it. The company and the start of the
  // period never change, so the body carries three keys only.
  const change = useMutation({
    mutationFn: (id: string) =>
      hrApi.updateSigner(id, { name: name.trim(), title: title.trim(), valid_to: to }),
    onSuccess: (saved) => {
      // The saved period STAYS selected (the owner checklist item 4 of 14 Nov 2026: after Save the
      // item stays selected, an edit keeps the item and the scroll). The row of the table keeps its
      // highlight and the form keeps the values that were saved, so the officer sees WHAT was written.
      // The edit mode is left with the Cancel control or by opening another row; the ADD keeps the
      // behaviour of today (the fields are cleared), it is a different control.
      setEditing(saved)
      setName(saved.name)
      setTitle(saved.title)
      setTo(saved.valid_to ?? '')
      // The change is a write like the add: the officer is told that the period was written (the
      // design rule 3, the state "success").
      toast.success(t('hr.signers.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.signers(recordId) })
    },
  })

  // The change is sent only when the end of the period is a day (or empty: an empty end opens the
  // period again). A day that does not exist is NOT sent: the server would read it as an empty end
  // and open the period again. The field names the reason under itself.
  const sendChange = () => {
    if (toProblem !== null) return
    if (!editing) return
    change.mutate(editing.record_id)
  }

  // Opening a row of the table puts the form in the edit mode: the fields carry the values of that
  // period. The start of the period is shown but not editable (the server refuses it).
  const openPeriod = (period: HrSignerPeriod) => {
    setEditing(period)
    setName(period.name)
    setTitle(period.title)
    setFrom(period.valid_from)
    setTo(period.valid_to ?? '')
    setToProblem(null)
    save.reset()
    change.reset()
  }

  // The fields that are still empty. The save is disabled while one of them is, and the hint under
  // the button names them (a disabled button says why it is disabled); the button points at the hint
  // so that the reason reaches the assistive tech as well. The end of the period may be empty: an
  // empty end opens the period again.
  const missing = (
    editing
      ? [
          name.trim() === '' ? t('hr.signers.field.name') : null,
          title.trim() === '' ? t('hr.signers.field.title') : null,
        ]
      : [
          name.trim() === '' ? t('hr.signers.field.name') : null,
          title.trim() === '' ? t('hr.signers.field.title') : null,
          from === '' ? t('hr.signers.field.from') : null,
        ]
  ).filter((field): field is string => field !== null)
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
              selectedId={editing?.record_id ?? null}
              onRowClick={(row) => openPeriod(row)}
              rowProps={(row) => ({ 'data-testid': `hr-signer-row-${row.record_id}` })}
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
            {editing ? t('hr.signers.edit.title') : t('hr.signers.new.title')}
          </h3>
        </div>
        <div className="lf-card__body lf-form">
          {save.isError && (
            <Banner tone="danger">{t(refusalId(save.error, 'hr.signers.refusal.company'))}</Banner>
          )}
          {change.isError && (
            <Banner tone="danger">{t(refusalId(change.error, 'hr.signers.refusal.notfound'))}</Banner>
          )}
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
          {editing ? (
            <>
              {/* The start of the period never changes: it is shown so that the officer sees WHICH
                  period he is changing, and it cannot be changed. */}
              <DateField
                label={t('hr.signers.field.from')}
                value={editing.valid_from}
                onChange={() => undefined}
                disabled
                data-testid="hr-signer-from"
              />
              <DateField
                id="hr-signer-to-input"
                label={t('hr.signers.column.to')}
                value={to}
                onChange={setTo}
                onProblem={setToProblem}
                data-testid="hr-signer-to"
              />
            </>
          ) : (
            <DateField
              label={t('hr.signers.field.from')}
              value={from}
              onChange={setFrom}
              data-testid="hr-signer-from"
            />
          )}
          <div className="lf-btn-row">
            {editing ? (
              <>
                <Button
                  variant="primary"
                  onClick={sendChange}
                  loading={change.isPending}
                  disabled={!complete || toProblem !== null}
                  aria-describedby={
                    !complete
                      ? 'hr-signer-save-hint'
                      : toProblem !== null
                        ? 'hr-signer-to-input-error'
                        : undefined
                  }
                  data-testid="hr-signer-save"
                >
                  {t('hr.signers.edit.save')}
                </Button>
                <Button
                  variant="secondary"
                  onClick={() => {
                    clear()
                    change.reset()
                  }}
                  data-testid="hr-signer-cancel"
                >
                  {t('hr.signers.edit.cancel')}
                </Button>
              </>
            ) : (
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
            )}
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
