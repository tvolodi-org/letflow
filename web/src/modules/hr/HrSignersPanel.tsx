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
 *  T-5366 (design T-5361 part a, screen 1): a row is one person's right to sign for the company. The form
 *  also holds the person (an employee card: the name and the position are filled from it and stay
 *  editable), the position in Kazakh and in Russian, the basis (the charter, or a power of attorney with
 *  its number and date; the end of the period is then its valid-until date), the preambles typed by a
 *  person and the mark of the MAIN signer. Only main periods close each other. A new row is marked main by
 *  default only when the company has no main signer; a person who marks it while there is an open one is
 *  told who stops being the main signer and from which day.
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
import { Checkbox } from '@/components/ui/Checkbox'
import { DataTable } from '@/components/ui/DataTable'
import { DateField } from '@/components/ui/DateField'
import { formatDateText } from '@/components/ui/dateTimeModel'
import { useFormMessages } from '@/components/ui/formMessages'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { todayIn } from './HrDismissal'
import { HrEmployeePicker } from './HrEmployeePicker'
import { hrEmployeesApi, hrRefusal } from './hrEmployees.api'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useToast } from '@/hooks/useToast'
import type { RendererState } from '@/utils/classifyError'
import { hrApi, type HrSignerExtras, type HrSignerPeriod } from './hr.api'
import { HrIntlProvider } from './hrMessages'

/** The refusal the server names in the `reason` member of the problem (`signer_period_overlap`,
 *  `field_invalid`, ...; `Letflow.Modules.RouterKit.unprocessable/3` sends the same `detail` for every one).
 *  The 404 of the two calls is not the same word: the add refuses a company that does not belong to your
 *  company, the change refuses a period that is not a period of your company. The overlap has its own words
 *  for a change: there the start of the period is locked, so the way out is the end date or the main mark. */
function refusalId(err: unknown, notFound: string, overlap = 'hr.signers.refusal.overlap'): string {
  const { status, reason } = hrRefusal(err)
  if (status === 403) return 'hr.signers.refusal.forbidden'
  if (status === 404) return notFound
  if (reason === 'signer_period_overlap') return overlap
  if (reason === 'signer_start_taken') return 'hr.signers.refusal.start_taken'
  if (reason === 'signer_period_in_use') return 'hr.signers.refusal.in_use'
  if (reason === 'legal_entity_not_found' || reason === 'legal_entity_inactive') {
    return 'hr.signers.refusal.company'
  }
  if (reason === 'field_invalid' || reason === 'field_not_allowed') return 'hr.signers.refusal.fields'
  return 'hr.signers.refusal.failed'
}

/** The optional fields of the form, as typed. */
interface Extras {
  employeeId: string
  titleKk: string
  basis: '' | 'charter' | 'power_of_attorney'
  basisNumber: string
  basisDate: string
  preambleKk: string
  preambleRu: string
  /** `null`: not chosen yet in the add form, the default of the company applies. */
  main: boolean | null
}

const NO_EXTRAS: Extras = {
  employeeId: '',
  titleKk: '',
  basis: '',
  basisNumber: '',
  basisDate: '',
  preambleKk: '',
  preambleRu: '',
  main: null,
}

const extrasOf = (period: HrSignerPeriod): Extras => ({
  employeeId: period.employee_id ?? '',
  titleKk: period.title_kk ?? '',
  basis: period.basis ?? '',
  basisNumber: period.basis_number ?? '',
  basisDate: period.basis_date ?? '',
  preambleKk: period.preamble_kk ?? '',
  preambleRu: period.preamble_ru ?? '',
  main: period.main !== false,
})

/** The body keys of the optional fields that differ from `before`; an emptied field is sent empty
 *  (the server clears it). The number and the date belong to a power of attorney only. */
function extrasBody(now: Extras, before: Extras): HrSignerExtras {
  const out: HrSignerExtras = {}
  const attorney = now.basis === 'power_of_attorney'
  if (now.employeeId !== before.employeeId) out.employee_id = now.employeeId
  if (now.titleKk.trim() !== before.titleKk) out.title_kk = now.titleKk.trim()
  if (now.basis !== before.basis) out.basis = now.basis
  if (attorney && now.basisNumber.trim() !== before.basisNumber) out.basis_number = now.basisNumber.trim()
  if (attorney && now.basisDate !== before.basisDate) out.basis_date = now.basisDate
  if (now.preambleKk.trim() !== before.preambleKk) out.preamble_kk = now.preambleKk.trim()
  if (now.preambleRu.trim() !== before.preambleRu) out.preamble_ru = now.preambleRu.trim()
  // A new row without a `main` key is a main one on the server.
  if (now.main !== null && now.main !== (before.main ?? true)) out.main = now.main
  return out
}

function HrSignersPanelInner({ recordId }: { recordId: string }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const locale = useUiLocale()
  const formMessages = useFormMessages()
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
  const [extras, setExtras] = useState<Extras>(NO_EXTRAS)
  const setExtra = <K extends keyof Extras>(key: K, value: Extras[K]) =>
    setExtras((prev) => ({ ...prev, [key]: value }))
  const org = useHrOrgOptions(keys)

  /** The person of the row is an employee card: the name and the position are filled from it and stay
   *  editable. A card that cannot be read leaves what is typed. */
  const pickPerson = (cardId: string) => {
    setExtra('employeeId', cardId)
    if (cardId === '') return
    void hrEmployeesApi.read(cardId).then(
      (card) => {
        const full = [card.surname, card.name, card.patronymic].filter(Boolean).join(' ')
        if (full !== '') setName(full)
        const position = org.positions.find((p) => p.id === card.position_id)
        if (position) {
          setTitle(position.nameRu || position.name || '')
          setExtra('titleKk', position.nameKk || '')
        }
      },
      () => undefined,
    )
  }

  // The periods of THIS company: the key carries the company, so another company of the tenant never
  // shows the periods of the company picked before.
  const periods = useQuery({
    queryKey: keys.signers(recordId),
    queryFn: () => hrApi.signers(recordId),
    retry: false,
  })

  // The main signer of the company as the list shows it: the open main period (a new main row closes it),
  // or a main period whose end has not come yet. An unknown list (the load failed) ticks nothing: a tick
  // nobody chose must never end somebody's period.
  const mainPeriods = (periods.data?.items ?? []).filter((period) => period.main !== false)
  const openMain = mainPeriods.find((period) => !period.valid_to)
  const hasMain = mainPeriods.some((period) => !period.valid_to || period.valid_to >= todayIn())
  const isMain = extras.main ?? (periods.data !== undefined && !hasMain)
  const chosen: Extras = { ...extras, main: isMain }
  // Who stops being the main signer: only the add of a main row ends a period, and the server refuses a
  // start that is not after the start of the open one, so such a date promises nothing.
  const replaced = !editing && isMain && openMain && (from === '' || from > openMain.valid_from) ? openMain : null
  // A change ends nobody's period: the server refuses a main period that shares a day with another main one.
  const clash = editing && isMain
    ? mainPeriods.find((period) =>
        period.record_id !== editing.record_id &&
        (to === '' || period.valid_from <= to) &&
        (!period.valid_to || from <= period.valid_to))
    : undefined

  const clear = () => {
    setEditing(null)
    setName('')
    setTitle('')
    setFrom('')
    setTo('')
    setToProblem(null)
    setExtras(NO_EXTRAS)
  }

  const save = useMutation({
    mutationFn: () =>
      hrApi.createSigner({
        legal_entity_id: recordId,
        name: name.trim(),
        title: title.trim(),
        valid_from: from,
        ...(to === '' ? {} : { valid_to: to }),
        ...extrasBody(chosen, NO_EXTRAS),
      }),
    onSuccess: () => {
      // only a row that ends somebody's period says so
      const message = replaced ? 'hr.signers.saved' : 'hr.signers.savedOther'
      clear()
      toast.success(t(message))
      void queryClient.invalidateQueries({ queryKey: keys.signers(recordId) })
    },
  })

  // The change of a period: the name, the title and the end of it. The company and the start of the
  // period never change, so the body carries three keys only.
  const change = useMutation({
    mutationFn: (id: string) =>
      hrApi.updateSigner(id, {
        name: name.trim(),
        title: title.trim(),
        valid_to: to,
        ...extrasBody(extras, editing ? extrasOf(editing) : NO_EXTRAS),
      }),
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
      setExtras(extrasOf(saved))
      // The change is a write like the add: the officer is told that the period was written (the
      // design rule 3, the state "success").
      toast.success(t(saved.main === false ? 'hr.signers.savedOther' : 'hr.signers.saved'))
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
    setExtras(extrasOf(period))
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
                  render: (row) => formatDateText(row.valid_from, locale),
                },
                {
                  key: 'valid_to',
                  label: t('hr.signers.column.to'),
                  mono: true,
                  render: (row) => (row.valid_to ? formatDateText(row.valid_to, locale) : '—'),
                },
                {
                  key: 'basis',
                  label: t('hr.signers.column.basis'),
                  render: (row) => t(`hr.signers.basis.${row.basis ?? 'none'}`),
                },
                {
                  key: 'main',
                  label: t('hr.signers.column.main'),
                  render: (row) => (row.main === false ? '—' : t('hr.signers.main.yes')),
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
            <Banner tone="danger">
              {t(refusalId(change.error, 'hr.signers.refusal.notfound', 'hr.signers.refusal.overlapChange'))}
            </Banner>
          )}
          <HrEmployeePicker
            name="hr-signer-person"
            label={t('hr.signers.field.person')}
            value={extras.employeeId}
            onChange={pickPerson}
          />
          <Field label={t('hr.signers.field.name')} width="m">
            <input
              name="name"
              value={name}
              maxLength={200}
              onChange={(e) => setName(e.target.value)}
              data-testid="hr-signer-name"
            />
          </Field>
          <Field label={t('hr.signers.field.titleKk')} width="m">
            <input
              name="title_kk"
              value={extras.titleKk}
              maxLength={200}
              onChange={(e) => setExtra('titleKk', e.target.value)}
              data-testid="hr-signer-title-kk"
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
          <Select
            label={t('hr.signers.field.basis')}
            width="m"
            name="hr-signer-basis"
            value={extras.basis}
            placeholder={t('hr.signers.basis.none')}
            options={[
              { value: 'charter', label: t('hr.signers.basis.charter') },
              { value: 'power_of_attorney', label: t('hr.signers.basis.power_of_attorney') },
            ]}
            onChange={(value) => setExtra('basis', value as Extras['basis'])}
          />
          {extras.basis === 'power_of_attorney' && (
            <>
              <Field label={t('hr.signers.field.basisNumber')} width="m">
                <input
                  name="basis_number"
                  value={extras.basisNumber}
                  maxLength={200}
                  onChange={(e) => setExtra('basisNumber', e.target.value)}
                  data-testid="hr-signer-basis-number"
                />
              </Field>
              <DateField
                label={t('hr.signers.field.basisDate')}
                value={extras.basisDate}
                onChange={(value) => setExtra('basisDate', value)}
                data-testid="hr-signer-basis-date"
              />
            </>
          )}
          {editing ? (
            <>
              {/* The start of the period never changes: it is shown so that the officer sees WHICH
                  period he is changing, and it cannot be changed. */}
              <div>
                <DateField
                  label={t('hr.signers.field.from')}
                  value={editing.valid_from}
                  onChange={() => undefined}
                  disabled
                  data-testid="hr-signer-from"
                />
                <p className="lf-hint" data-testid="hr-signer-from-locked">
                  {formMessages.permanent}
                </p>
              </div>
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
            <>
              <DateField
                label={t('hr.signers.field.from')}
                value={from}
                onChange={setFrom}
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
          )}
          <Field label={t('hr.signers.field.preambleKk')}>
            <textarea
              name="preamble_kk"
              rows={3}
              value={extras.preambleKk}
              maxLength={1000}
              onChange={(e) => setExtra('preambleKk', e.target.value)}
              data-testid="hr-signer-preamble-kk"
            />
          </Field>
          <Field label={t('hr.signers.field.preambleRu')}>
            <textarea
              name="preamble_ru"
              rows={3}
              value={extras.preambleRu}
              maxLength={1000}
              onChange={(e) => setExtra('preambleRu', e.target.value)}
              data-testid="hr-signer-preamble-ru"
            />
          </Field>
          <div>
            <Checkbox
              label={t('hr.signers.field.main')}
              checked={isMain}
              onChange={(value) => setExtra('main', value)}
              data-testid="hr-signer-main"
            />
            {clash && (
              <p className="lf-hint" role="status" data-testid="hr-signer-main-taken">
                {t('hr.signers.main.taken', { name: clash.name })}
              </p>
            )}
            {replaced && (
              <p className="lf-hint" role="status" data-testid="hr-signer-main-hint">
                {from === ''
                  ? t('hr.signers.main.replacesUndated', { name: replaced.name })
                  : t('hr.signers.main.replaces', { name: replaced.name, date: formatDateText(from, locale) })}
              </p>
            )}
          </div>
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
                disabled={!complete || toProblem !== null}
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
