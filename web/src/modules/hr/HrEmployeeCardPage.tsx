/** HrEmployeeCardPage — the card of one employee (HR slice H1, build row W2; BP-HR-03).
 *
 *  The card of the Chief HR Officer: the personal sheet of the employee, the change of it, and the change log
 *  (who, when, field, old value, new value). The change log is the record's own event history, served by the
 *  HR route to the HR role only (design `docs/bp/hr/h1-module-shell.md` section 4.3).
 *
 *  The card is the detail pane of the list of the cards (the rule 2a of the design system: one record is read
 *  and written in the pane of the list, never on a page of its own). The route `hr/employees/:id` opens it in
 *  that pane, and the id of the record stays in the address: a link and a reload keep the card open.
 *
 *  A dismissed card is read-only (design 4.2, В9: no erase function; the data stays). A caller without the HR
 *  permission gets the same 404 as for an unknown card (INV-5): the screen says the card does not exist and
 *  shows nothing of it.
 *
 *  Invented people only (D-261). */
import { Fragment, useEffect, useMemo, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link, useNavigate } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { useHrQueryKeys } from './hrQueryKeys'
import { useHrPrintLanguages } from '@/hooks/useHrPrintLanguages'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Dialog } from '@/components/ui/Dialog'
import { DataTable } from '@/components/ui/DataTable'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { FormSection } from '@/components/ui/FormSection'
import { NewMenu } from '@/components/ui/NewMenu'
import { PrintAction } from '@/components/ui/PrintPreviewDialog'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { Tabs } from '@/components/ui/Tabs'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { useDictionaryNameFinder } from '@/hooks/useDictionaries'
import { useToast } from '@/hooks/useToast'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { formatDate, formatDateTime } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import HrDeductionsForm, { useFreshCardRead } from './HrDeductionsForm'
import HrEmployeeForm, { HR_CARD_FIELDS, HR_CARD_GROUPS, hrFieldByKey, type HrEmployeeValues, type HrFieldSpec } from './HrEmployeeForm'
import { HR_ORDER_TONES, hrApi, type HrOrderKind } from './hr.api'
import {
  hrEmployeesApi,
  hrFieldRefusalId,
  hrRefusal,
  hrRefusalId,
  type HrCard,
  type HrEmployeeDocument,
} from './hrEmployees.api'
import { HrContractTab } from './HrContractTab'
import { HrDismissalTab } from './HrDismissal'
import type { DismissalType } from './hrDismissal.api'
import { HrLeaveTab } from './HrLeaveTab'
import { HrIntlProvider } from './hrMessages'
import { printErrorId } from './hrPrint'
import { cardPrintDocuments } from './hrPrintDocuments'
import { signerPrintNotice } from './HrSignerField'

/** One list of facts of the card: label and value, an empty value is a dash. */
function CardFacts({ rows }: { rows: [string, string, boolean][] }) {
  return (
    <dl className="lf-dl">
      {rows.map(([label, value, mono]) => (
        <Fragment key={label}>
          <dt>{label}</dt>
          <dd className={mono ? 'mono' : undefined}>{value === '' ? '—' : value}</dd>
        </Fragment>
      ))}
    </dl>
  )
}

/** The raw value of a card field: what the change form fills its fields with. */
function rawValue(card: HrCard, key: string): string | boolean {
  const value = (card as unknown as Record<string, unknown>)[key]
  if (value === undefined || value === null || value === '') return ''
  if (typeof value === 'boolean') return value
  return String(value)
}

/** The fields the server accepts an empty value for: the text fields of the card, except the two the card
 *  requires (the surname and the name) and the IIN (the server matches it against its pattern, so an empty
 *  value is refused). The two dates are refused as well (`Letflow.Modules.Hr.Cards.check_card/1` parses them).
 *  A field outside this list cannot be emptied from the screen, and the screen says so instead of reporting a
 *  change that the server did not write. */
const CLEARABLE = new Set([
  'patronymic',
  'birth_place',
  'citizenship',
  'id_doc_kind',
  'id_doc_number',
  'id_doc_issuer',
  'registration_address',
  'residence_address',
  'personal_email',
  'bank_name',
  'bank_bik',
  'bank_account',
  'family_data',
  'education',
])

/** The tone of a status pill: the word carries the meaning, the colour only supports it. */
function statusTone(status: string | null | undefined): StatusTone {
  if (status === 'working') return 'success'
  if (status === 'candidate') return 'info'
  return 'neutral'
}

/** The refusal of the probation mark: the server names the reason (the employee does not work, the card
 *  carries no probation, the mark is already set). */
function probationRefusalId(err: unknown): string {
  // The hiring refusals of the hr router carry their code as the `detail` of the problem
  // (`Letflow.Api.Response.unprocessable/2`), not as a `reason` extension member.
  const reason = (err as { details?: { detail?: unknown } } | null | undefined)?.details?.detail
  if (reason === 'not_working') return 'hr.employees.card.probation.notWorking'
  if (reason === 'no_probation') return 'hr.employees.card.probation.noProbation'
  if (reason === 'already_passed') return 'hr.employees.card.probation.alreadyPassed'
  return 'hr.employees.card.probation.failed'
}

/** The cap of the server's list of the documents of an employee (`Letflow.Modules.Hr.Orders`, 500 rows);
 *  the notice says it when more rows exist than the server read. */
const DOCUMENTS_LIST_CAP = 500

/** The Escape of the print dialog belongs to the dialog (REQ-938 criterion 10: the Escape closes the
 *  dialog and the focus comes back to the opener). The card is the detail pane of the list of the cards,
 *  and the pane closes on an Escape of its own (`ListDetail`: an unsaved form owns the key, otherwise the
 *  pane closes) -- so an Escape that starts inside a dialog is marked as handled here, and the pane keeps
 *  the card open under it.
 *
 *  `preventDefault` and NOT `stopPropagation`: the focus trap of the shared dialog listens on the window,
 *  which the event reaches only when it is not stopped, and the pane of the list skips an event that is
 *  already handled (`e.defaultPrevented`). An Escape on the closed trigger is not inside a dialog and
 *  still closes the pane. */
function keepEscapeInDialog(e: React.KeyboardEvent): void {
  if (e.key !== 'Escape') return
  const target = e.target as HTMLElement | null
  if (target?.closest('[role="dialog"]') == null) return
  e.preventDefault()
}

/** The fields of the statement of the tax deductions (H3, build task B5; `Letflow.Modules.Hr.Cards`): the nine
 *  ticks of the Ministry form and the date of the statement. They are not part of the personal sheet of H1
 *  (`HR_CARD_FIELDS`), but the change log of the card carries them (the log compares every field the card
 *  document holds), so the log names them the way the screen names the other fields and reads their values the
 *  same way: a tick reads "yes" or "no", the date reads as a date. */
const DEDUCTION_FIELDS: Record<string, HrFieldSpec> = {
  tax_deduction_1: { key: 'tax_deduction_1', kind: 'bool' },
  tax_deduction_2: { key: 'tax_deduction_2', kind: 'bool' },
  tax_deduction_3: { key: 'tax_deduction_3', kind: 'bool' },
  tax_deduction_4: { key: 'tax_deduction_4', kind: 'bool' },
  tax_deduction_5: { key: 'tax_deduction_5', kind: 'bool' },
  tax_deduction_6: { key: 'tax_deduction_6', kind: 'bool' },
  tax_deduction_7: { key: 'tax_deduction_7', kind: 'bool' },
  tax_deduction_8: { key: 'tax_deduction_8', kind: 'bool' },
  tax_deduction_9: { key: 'tax_deduction_9', kind: 'bool' },
  tax_deduction_statement_date: { key: 'tax_deduction_statement_date', kind: 'date' },
}

/** The field of the card a value belongs to: the personal sheet of H1, or the statement of the tax deductions
 *  of H3. */
function fieldSpec(field: string): HrFieldSpec | undefined {
  return HR_CARD_FIELDS.find(f => f.key === field) ?? DEDUCTION_FIELDS[field]
}

/** The probation of the card (HR slice H3, build row B9; BP-HR-33; design `docs/bp/hr/h3-hiring.md` 5): the
 *  end date the hiring order copied and the "probation passed" mark. The mark is a data form on the card:
 *  one action, no document (В10). The server writes the date and who, and it refuses the mark when the
 *  employee is not working, when the card carries no probation or when the mark is already set. */
function ProbationBlock({ card }: { card: HrCard }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const locale = useUiLocale()
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()
  const toast = useToast()
  const [error, setError] = useState<string | null>(null)

  const mark = useMutation({
    mutationFn: () => hrApi.markProbationPassed(card.record_id),
    onSuccess: () => {
      toast.success(t('hr.employees.card.probation.marked'))
      void queryClient.invalidateQueries({ queryKey: keys.employee(card.record_id) })
      // The change log of the card names the mark (the officer, the day, the field).
      void queryClient.invalidateQueries({ queryKey: keys.employeeHistory(card.record_id) })
    },
    onError: (err: unknown) => setError(t(probationRefusalId(err))),
  })

  const endsOn = card.probation_end_date ?? ''
  const passedOn = card.probation_passed_date ?? ''
  const working = card.status === 'working'
  /** The mark is offered only where the server accepts it: a working employee with a probation and no mark
   *  yet. Everywhere else the block says why there is nothing to mark (owner checklist 23). */
  const canMark = working && endsOn !== '' && passedOn === ''

  return (
    <section className="lf-card" aria-labelledby="hr-employee-probation-title">
      <div className="lf-card__head">
        <h3 className="lf-card__title" id="hr-employee-probation-title">
          {t('hr.employees.card.probation.title')}
        </h3>
      </div>
      <div className="lf-card__body lf-form">
        {passedOn !== '' ? (
          <p data-testid="hr-employee-probation-passed">
            {t('hr.employees.card.probation.passed', { date: formatDate(passedOn, undefined, locale) })}
          </p>
        ) : endsOn !== '' ? (
          <p data-testid="hr-employee-probation-ends">
            {t('hr.employees.card.probation.endsOn', { date: formatDate(endsOn, undefined, locale) })}
          </p>
        ) : (
          <p data-testid="hr-employee-probation-none">{t('hr.employees.card.probation.none')}</p>
        )}
        {!canMark && !passedOn && endsOn !== '' && !working && (
          <p className="lf-hint" data-testid="hr-employee-probation-not-working">
            {t('hr.employees.card.probation.notWorking')}
          </p>
        )}
        {error && <Banner tone="danger">{error}</Banner>}
        {canMark && (
          <div className="lf-btn-row">
            <Button
              variant="primary"
              onClick={() => mark.mutate()}
              loading={mark.isPending}
              data-testid="hr-employee-probation-mark"
            >
              {t('hr.employees.card.probation.mark')}
            </Button>
          </div>
        )}
      </div>
    </section>
  )
}

/** The tabs of the card. The list the address may name is the one of the route (hrRoutes.tsx::CARD_TABS);
 *  this type is the list of the panes, and both must agree (REQ-941 part 4, SR-21 adds `contract`). */
export type HrCardTab = 'card' | 'history' | 'documents' | 'leave' | 'dismissal' | 'contract'

function HrEmployeeCardInner({
  id,
  initialTab = 'card',
  initialDismissalType,
  onDirtyChange,
}: {
  id: string
  initialTab?: HrCardTab
  /** The type of the dismissal the tab opens with (T-4750: the "New order" menu of the register opens
   *  the dismissal of a kind at its form). */
  initialDismissalType?: DismissalType
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const locale = useUiLocale()
  const org = useHrOrgOptions(useHrQueryKeys())
  const keys = useHrQueryKeys()
  const queryClient = useQueryClient()
  const navigate = useNavigate()
  const access = useAccess()
  // T-5464: the card documents whose languages come out of ONE file (the labour contract: one Word
  // file with a Kazakh and a Russian column), so their print asks no language.
  const printLanguages = useHrPrintLanguages({
    readKey: keys.printLanguages(),
    read: hrApi.printLanguages,
  })

  const [tab, setTab] = useState<string>(initialTab)
  /** The leave tab stays mounted once opened: a tab switch must not drop a typed application. */
  const [leaveSeen, setLeaveSeen] = useState(initialTab === 'leave')
  if (tab === 'leave' && !leaveSeen) setLeaveSeen(true)
  /** The dismissal tab exists once "Dismiss" was pressed, and stays mounted like the leave tab. */
  const [dismissalSeen, setDismissalSeen] = useState(initialTab === 'dismissal')
  /** The contract tab (REQ-941 part 4, SR-21) stays mounted once opened, like the leave tab. */
  const [contractSeen, setContractSeen] = useState(initialTab === 'contract')
  if (tab === 'contract' && !contractSeen) setContractSeen(true)
  const [editing, setEditing] = useState(false)
  /** T-4742: the archive dialog (a required reason) and its refusal. */
  const [archiving, setArchiving] = useState(false)
  const [archiveReason, setArchiveReason] = useState('')
  const [archiveError, setArchiveError] = useState<string | null>(null)
  /** The refusal of the reason stands at the field of the reason (the field of the form names it); a refusal of
   *  the write itself stands in the banner of the dialog. */
  const [archiveReasonError, setArchiveReasonError] = useState<string | null>(null)
  const [values, setValues] = useState<HrEmployeeValues>({})
  /** The print of the documents of the card (BP-HR-35): the FILLED form of each of them (the empty
   *  form is on the list of the cards, where it needs no card). The menu lists the NAMES of the six
   *  documents and the shared dialog prints the chosen one (REQ-938). A refused print keeps the message
   *  id of the module: the dialog shows it in its own banner. */
  const [printError, setPrintError] = useState<string | null>(null)

  const card = useQuery({
    queryKey: keys.employee(id),
    queryFn: () => hrEmployeesApi.read(id),
    enabled: id !== '',
    retry: false,
    refetchOnMount: 'always',
  })
  const fresh = useFreshCardRead(card)
  /** The names of the platform dictionaries (T-5085): the four fields of the card that store the code of a
   *  value show the name of that code. The codes of the card are the ones the screen asks about, so a value
   *  the tenant deactivated later is read by its code (the server keeps a hidden value readable). */
  const dictionaryName = useDictionaryNameFinder(
    HR_CARD_FIELDS.filter(f => f.kind === 'dictionary' && f.dictionary !== undefined).map(f => ({
      dictionary: f.dictionary as string,
      code: String(rawValue(card.data ?? ({} as HrCard), f.key)),
    })),
  )
  const afterArchiveChange = (): void => {
    void queryClient.invalidateQueries({ queryKey: keys.employee(id) })
    void queryClient.invalidateQueries({ queryKey: keys.employeeHistory(id) })
    void queryClient.invalidateQueries({ queryKey: keys.employeesAll() })
  }
  const archive = useMutation({
    mutationFn: () => hrEmployeesApi.archive(id, archiveReason.trim()),
    onSuccess: () => {
      toast.success(t('hr.employees.archive.done'))
      setArchiving(false)
      setArchiveReason('')
      setArchiveError(null)
      setArchiveReasonError(null)
      afterArchiveChange()
    },
    onError: (err: unknown) => {
      // The refusal of the reason belongs to the field of the reason (the rule of the forms: the error stands
      // next to the control it names); every other refusal stands in the banner of the dialog.
      const reason = hrRefusal(err).reason
      if (reason === 'reason_required' || reason === 'reason_too_long') {
        setArchiveReasonError(t(hrRefusalId(err)))
        setArchiveError(null)
      } else {
        setArchiveReasonError(null)
        setArchiveError(t(hrRefusalId(err)))
      }
    },
  })
  const restore = useMutation({
    mutationFn: () => hrEmployeesApi.restore(id),
    onSuccess: () => {
      toast.success(t('hr.employees.restore.done'))
      afterArchiveChange()
    },
    onError: (err: unknown) => toast.error(t(hrRefusalId(err))),
  })
  const history = useQuery({
    queryKey: keys.employeeHistory(id),
    queryFn: () => hrEmployeesApi.history(id),
    enabled: tab === 'history' && id !== '',
    retry: false,
  })
  /** The documents of the employee (HR slice H7, build row H7-3): the orders that name the employee or
   *  carry it in a line, and the kinds the company offers under "New document". The list is read when the
   *  tab is open, so the card itself does not wait for it. */
  const documents = useQuery({
    queryKey: keys.employeeDocuments(id),
    queryFn: () => hrEmployeesApi.documents(id),
    enabled: tab === 'documents' && id !== '',
    retry: false,
  })
  /** The registry of the kinds the caller may create (T-5096, REQ-940 part 2): the read the "New order"
   *  menu of the register makes (`GET /api/v1/modules/hr/order-kinds`). The SAME query key, so the card
   *  and the register share one cache and one request; the menu of the tab is built from this list and
   *  never from a constant of the screen. */
  const kinds = useQuery({
    queryKey: keys.orderKinds(),
    queryFn: () => hrApi.orderKinds(),
    enabled: tab === 'documents' && id !== '',
    retry: false,
  })

  const save = useMutation({
    mutationFn: (attrs: Record<string, unknown>) => hrEmployeesApi.update(id, attrs),
    onSuccess: answer => {
      toast.success(t('hr.employees.card.saved'))
      // The answer of a change carries the same warning of the same full name as the answer of a create
      // (A-31): it is a warning, not a refusal.
      if ((answer.warnings ?? []).includes('same_full_name')) {
        toast.warning(t('hr.employees.warning.sameFullName'))
      }
      setEditing(false)
      void queryClient.invalidateQueries({ queryKey: keys.employee(id) })
      void queryClient.invalidateQueries({ queryKey: keys.employeeHistory(id) })
      // The list of the cards shows the change at once: the list carries the filter in its key, so every
      // filter of it is invalidated.
      void queryClient.invalidateQueries({ queryKey: keys.employeesAll() })
    },
  })

  function startEditing(): void {
    const current = card.data
    const next: HrEmployeeValues = {}
    for (const field of HR_CARD_FIELDS) {
      next[field.key] = rawValue(current ?? ({} as HrCard), field.key)
    }
    setValues(next)
    setEditing(true)
  }

  function change(key: string, value: string | boolean): void {
    setValues(prev => ({ ...prev, [key]: value }))
  }

  /** The document of a row of the Documents tab opens in the order screen of slice H2 (the route names the
   *  order, so a link and a reload keep it open). */
  function openDocument(recordId: string): void {
    navigate(`/admin/hr/orders/${encodeURIComponent(recordId)}`)
  }

  /** "New document" opens the draft form of the kind with the card's employee already in the first line
   *  (the officer adds the other employees and the amounts). The kind is the one the company offers (the
   *  module setting `unlinked_kinds` of the server), never a constant of the screen. */
  function startDocument(kind: string): void {
    navigate(`/admin/hr/orders/new?kind=${encodeURIComponent(kind)}&employee=${encodeURIComponent(id)}`)
  }

  const current = card.data

  /** The kinds the company offers under "New document" (the module setting `unlinked_kinds` of the server,
   *  HR slice H7 build row H7-1). The menu of the tab is read from the server and not from a constant of
   *  the screen: a kind moves from "unlinked" to a process by configuration. */
  const unlinkedKinds = useMemo<string[]>(() => documents.data?.unlinked_kinds ?? [], [documents.data])

  /** The entries of the menu "New document" (T-5096, REQ-940 part 2): the kinds of the company's list
   *  whose start in the registry of the server is a DRAFT -- the kinds the officer writes by hand -- in
   *  the order of the registry. A kind with another start is never offered here, even when a tenant
   *  stored it in its list: the hiring starts a process, the leave and the dismissal are written from
   *  the tab of the card, the cancellation is made from the order screen (REQ-940 criterion 4). A kind
   *  the caller may not create is not offered either (the server filters the list, the web checks the
   *  atom the entry names). */
  const offeredKinds = useMemo<HrOrderKind[]>(() => {
    const list = new Set(unlinkedKinds)
    return (kinds.data?.items ?? []).filter(
      entry =>
        entry.start === 'draft' &&
        list.has(entry.kind) &&
        (entry.permission === undefined || access.can(entry.permission)),
    )
  }, [kinds.data, unlinkedKinds, access])

  /** The change the officer has not saved yet: the form of the card holds a value that differs from the value
   *  the server has. The pane of the list keeps the Escape key while it does (a close would drop the change). */
  const [statementDirty, setStatementDirty] = useState(false)
  const [dismissalDirty, setDismissalDirty] = useState(false)
  const editDirty = editing
    ? HR_CARD_FIELDS.some(field => {
        const typed = values[field.key]
        const stored = rawValue(current ?? ({} as HrCard), field.key)
        const typedText = typed === undefined || typed === null ? '' : String(typed)
        const storedText = String(stored)
        return typedText !== storedText
      })
    : false
  const dirty = editDirty || statementDirty || dismissalDirty
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  /** The fields the officer emptied that the server refuses to empty: the screen says so under the field and
   *  does not report a change the server did not write. */
  const cannotClear: string[] = editing
    ? HR_CARD_FIELDS.filter(field => {
        const value = values[field.key]
        const stored = rawValue(current ?? ({} as HrCard), field.key)
        const emptied = value === '' || value === undefined || value === null
        return emptied && stored !== '' && !CLEARABLE.has(field.key)
      }).map(field => field.key)
    : []

  function submit(): void {
    if (cannotClear.length > 0) return
    const attrs: Record<string, unknown> = {}
    for (const field of HR_CARD_FIELDS) {
      const value = values[field.key]
      if (value === '' || value === undefined || value === null) {
        // A field the officer emptied: the server keeps the old value when the field is left out, so the
        // empty value is sent for the fields the server accepts empty.
        const stored = rawValue(current ?? ({} as HrCard), field.key)
        if (stored !== '' && CLEARABLE.has(field.key)) attrs[field.key] = ''
        continue
      }
      attrs[field.key] = value
    }
    save.mutate(attrs)
  }

  const refusal = hrRefusal(save.error)
  const serverError = refusal.field ? { [refusal.field]: t(hrFieldRefusalId(save.error)) } : {}
  // The error of a field the server refuses to empty stands under that field.
  const errors: Record<string, string> = { ...serverError }
  for (const key of cannotClear) errors[key] = t('hr.employees.card.cannotClear')

  const archived = current?.archived === true
  const dismissed = current?.status === 'dismissed'
  const status = (card.error as { status?: number } | null | undefined)?.status
  // A card the caller may not see answers the same 404 as an unknown card (INV-5): the screen says that the
  // card does not exist and shows nothing of it.
  const notFound = card.isError && (status === 404 || status === 403)
  const state = card.isLoading ? 'loading' : 'success'

  // A value the catalogue does not hold (an enum code the server may add) is shown as it is: the screen never
  // shows a missing message in place of a value.
  const known = (id: string): boolean => id in intl.messages
  const text = (id: string, fallback: string): string => (known(id) ? t(id) : fallback)

  /** The value of a card field as the screen shows it: the flags and the enum codes are the texts of the
   *  catalogue in the language of the screen, never the code of the server. The change log reads the same
   *  values (a change of the status reads "working", not the code of the server). */
  const displayValue = (spec: HrFieldSpec | undefined, raw: unknown): string => {
    if (raw === undefined || raw === null || raw === '') return ''
    const value = typeof raw === 'boolean' ? raw : String(raw)
    const kind = spec?.kind
    // A flag is a flag wherever it stands: a tick of the statement of the tax deductions reads "yes" or "no",
    // never "true" or "false".
    if (kind === 'bool' || typeof raw === 'boolean') {
      return text(`hr.card.flag.${value ? 'yes' : 'no'}`, value ? 'yes' : 'no')
    }
    if (kind === 'gender') return text(`hr.card.gender.${value}`, String(value))
    if (kind === 'status') return text(`hr.card.status.${value}`, String(value))
    if (kind === 'date') return formatDate(String(value), undefined, locale)
    // T-5085 (SR-19): four fields of the card store the CODE of a value of a platform dictionary; the screen
    // shows the NAME of that code in the language of the screen. A code no dictionary holds (an old free-text
    // value) is shown as it is: nothing is invented.
    if (kind === 'dictionary' && spec?.dictionary) {
      const code = String(value)
      return dictionaryName(spec.dictionary, code) ?? code
    }
    return String(value)
  }

  /** The value of a row of the change log: the same mapping as the card itself, so a change of the status or
   *  of the gender reads in the language of the screen. */
  const historyValue = (field: string, raw: unknown): string => {
    if (raw === null || raw === undefined) return '—'
    if (typeof raw === 'string' || typeof raw === 'boolean') {
      // A value of a field of the card: the flags and the enum codes are the texts of the catalogue.
      return displayValue(fieldSpec(field), raw) || '—'
    }
    // A value with a shape: its JSON, never the text of `String/1` on an object.
    if (typeof raw === 'number') return String(raw)
    try {
      return JSON.stringify(raw) ?? '—'
    } catch {
      return '—'
    }
  }

  const rows: [string, string, boolean][] = current
    ? [
        [t('hr.employees.column.personnelNumber'), current.personnel_number ?? '', true],
        [t('hr.card.field.org_unit_id'), org.units.find(u => u.id === current.org_unit_id)?.label ?? '', false],
        [t('hr.card.field.position_id'), org.positions.find(p => p.id === current.position_id)?.label ?? '', false],
      ]
    : []

  /** The rows of each group of the card, in the order of the form (design T-5359, screen 1). */
  const groupRows: { id: string; rows: [string, string, boolean][] }[] = current
    ? HR_CARD_GROUPS.map(group => ({
        id: group.id,
        rows: group.rows.flat().map(key => {
          const field = hrFieldByKey(key)
          return [
            t(`hr.card.field.${field.key}`),
            displayValue(field, (current as unknown as Record<string, unknown>)[field.key]),
            field.mono === true,
          ]
        }),
      }))
    : []

  const name = current ? [current.surname, current.name, current.patronymic].filter(Boolean).join(' ') : ''

  return (
    <>
      <DetailHeader
        title={name || t('hr.employees.card.title')}
        path={t('hr.employees.card.title')}
        status={
          current ? (
            // T-4742 (the gui_review finding of 18 Dec 2026): an archived card shows the archived state in
            // the header pill too, with the neutral tone of the list, so that one screen carries one status
            // word (the list said "Archived", the header said "Working" next to the archive banner).
            <StatusPill
              tone={archived ? 'neutral' : statusTone(current.status)}
              data-testid="hr-employee-card-status"
            >
              {archived
                ? t('hr.employees.archived')
                : text(`hr.card.status.${current.status ?? 'candidate'}`, current.status ?? 'candidate')}
            </StatusPill>
          ) : undefined
        }
        actions={
          current ? (
            <>
              {/* The print dialog is a modal of its own: its Escape closes the dialog and not the card
                  (the card is the pane of the list of the cards, and the pane closes on an Escape). */}
              <div onKeyDown={keepEscapeInDialog}>
                <PrintAction
                  label={t('hr.print.cardForms')}
                  testId="hr-employee-card-print"
                  documents={cardPrintDocuments(
                    t,
                    'filled',
                    current.record_id,
                    header => signerPrintNotice(header, t, locale),
                    printLanguages,
                  )}
                  defaultLocale={locale}
                  errorId={printError ?? undefined}
                  onError={err => setPrintError(printErrorId(err))}
                />
              </div>
              {!dismissed && !archived && !editing && (
                <Button variant="secondary" size="sm" onClick={startEditing} data-testid="hr-employee-card-edit">
                  {t('hr.employees.card.edit')}
                </Button>
              )}
              {/* T-4742 (the gui_review finding of 18 Dec 2026): a dismissed card is read-only, so it is
                  not offered for the archive either (the Edit action above carries the same guard). */}
              {!dismissed && !archived && !editing && (
                <Button
                  variant="secondary"
                  size="sm"
                  onClick={() => {
                    setArchiveError(null)
                    setArchiveReasonError(null)
                    setArchiving(true)
                  }}
                  data-testid="hr-employee-card-archive"
                >
                  {t('hr.employees.archive.action')}
                </Button>
              )}
              {archived && (
                <Button
                  variant="secondary"
                  size="sm"
                  loading={restore.isPending}
                  onClick={() => restore.mutate()}
                  data-testid="hr-employee-card-restore"
                >
                  {t('hr.employees.restore.action')}
                </Button>
              )}
              {current.status === 'working' && !archived && !editing && (
                <Button
                  variant="secondary"
                  size="sm"
                  onClick={() => {
                    setDismissalSeen(true)
                    setTab('dismissal')
                  }}
                  data-testid="hr-employee-card-dismiss"
                >
                  {t('hr.dismissal.start')}
                </Button>
              )}
            </>
          ) : undefined
        }
      />
      <QueryStateBoundary state={state} onRetry={() => void card.refetch()}>
        {notFound && <Banner tone="danger">{t('hr.employees.notFound')}</Banner>}
        {card.isError && !notFound && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void card.refetch()}>
                {t('hr.employees.retry')}
              </Button>
            }
          >
            {t('hr.employees.loadError')}
          </Banner>
        )}

        {current && (
          <>
            {dismissed && <Banner tone="info">{t('hr.employees.card.readOnly')}</Banner>}
            {archived && (
              <Banner tone="info">
                {t('hr.employees.archive.banner', {
                  date: formatDate(current.archived_at ?? '', undefined, locale),
                  reason: current.archive_reason ?? '—',
                })}
              </Banner>
            )}
            <Dialog
              open={archiving}
              title={t('hr.employees.archive.title')}
              confirmText={t('hr.employees.archive.confirm')}
              confirmVariant="danger"
              confirmDisabled={archiveReason.trim() === ''}
              isLoading={archive.isPending}
              error={archiveError}
              onConfirm={() => archive.mutate()}
              onCancel={() => setArchiving(false)}
              testId="hr-employee-archive-dialog"
            >
              <p data-testid="hr-employee-archive-who">
                {t('hr.employees.archive.body', { name, number: current.personnel_number ?? '—' })}
              </p>
              <Field
                label={t('hr.employees.archive.reason')}
                width="l"
                error={archiveReasonError ?? undefined}
                data-testid="hr-employee-archive-reason-field"
              >
                <textarea
                  name="hr-employee-archive-reason"
                  value={archiveReason}
                  maxLength={1000}
                  rows={3}
                  onChange={e => setArchiveReason(e.target.value)}
                />
              </Field>
            </Dialog>
            {save.isError && !refusal.field && (
              <Banner tone="danger">{t(hrRefusalId(save.error))}</Banner>
            )}
            {/* The units and the positions could not be read: the card cannot name the unit of the employee, so
                the screen says that the lists are unreadable (the '—' of the sheet is not a value). */}
            {(org.unitsUnavailable || org.positionsUnavailable) && (
              <p className="lf-hint" data-testid="hr-employee-card-org-unavailable">
                {t('hr.employees.options.unavailable')}
              </p>
            )}
            {/* The read of the units and of the positions stopped at its bound: the card names its unit from
                that list, so the screen says that the list is a part of the company (owner checklist 15). */}
            {(org.unitsTruncated || org.positionsTruncated) && (
              <p className="lf-hint" data-testid="hr-employee-card-org-limited">
                {t('hr.employees.options.truncated', { units: org.units.length, positions: org.positions.length })}
              </p>
            )}

            {/* REQ-939 (SR-17): the hirings screen and the two hiring registers are one click away. They are
                reads behind the same permission as the card (HR_ACCESS), so they stand in every state of a
                loaded card, and not over the load error. */}
            {!card.isError && (
              <nav
                className="lf-btn-row"
                aria-label={t('hr.employees.card.links.label')}
                data-testid="hr-employee-card-links"
              >
                <Link className="lf-link" to="/admin/hr/hirings" data-testid="hr-employee-link-hirings">
                  {t('hr.employees.card.links.hirings')}
                </Link>
                <Link
                  className="lf-link"
                  to="/admin/hr/registers/contracts"
                  data-testid="hr-employee-link-registers-contracts"
                >
                  {t('hr.employees.card.links.contracts')}
                </Link>
                <Link
                  className="lf-link"
                  to="/admin/hr/registers/assignments"
                  data-testid="hr-employee-link-registers-assignments"
                >
                  {t('hr.employees.card.links.assignments')}
                </Link>
              </nav>
            )}

            <Tabs
              items={[
                { id: 'card', label: t('hr.employees.card.tab') },
                { id: 'leave', label: t('hr.leave.tab') },
                { id: 'contract', label: t('hr.contract.card.tab') },
                { id: 'documents', label: t('hr.employees.card.documentsTab') },
                { id: 'history', label: t('hr.employees.card.historyTab') },
                ...(dismissalSeen ? [{ id: 'dismissal', label: t('hr.dismissal.tab') }] : []),
              ]}
              selected={tab}
              onChange={setTab}
              idPrefix="hr-employee"
            />

            {tab === 'card' && (
              <section className="lf-card" aria-labelledby="hr-employee-card-title">
                <div className="lf-card__head">
                  <h3 className="lf-card__title" id="hr-employee-card-title">
                    {t('hr.employees.card.title')}
                  </h3>
                </div>
                <div className="lf-card__body">
                  {editing ? (
                    <div className="lf-form">
                      <HrEmployeeForm
                        values={values}
                        onChange={change}
                        errors={errors}
                        disabled={save.isPending}
                      />
                      {cannotClear.length > 0 && (
                        <p className="lf-hint" data-testid="hr-employee-card-cannot-clear">
                          {t('hr.employees.card.hint.cannotClear', {
                            fields: cannotClear.map(key => t(`hr.card.field.${key}`)).join(', '),
                          })}
                        </p>
                      )}
                      <div className="lf-btn-row">
                        <Button
                          variant="primary"
                          onClick={submit}
                          loading={save.isPending}
                          disabled={cannotClear.length > 0}
                          aria-describedby={
                            cannotClear.length > 0 ? 'hr-employee-card-cannot-clear' : undefined
                          }
                          data-testid="hr-employee-card-save"
                        >
                          {t('hr.employees.card.save')}
                        </Button>
                        {/* Cancel leaves the edit: the refusal of a refused save does not stay over the sheet. */}
                        <Button
                          variant="ghost"
                          onClick={() => {
                            setEditing(false)
                            save.reset()
                          }}
                        >
                          {t('hr.employees.card.cancel')}
                        </Button>
                      </div>
                    </div>
                  ) : (
                    <div className="lf-form lf-hr-facts" data-testid="hr-employee-card-facts">
                      <CardFacts rows={rows} />
                      {groupRows.map(group => (
                        <FormSection key={group.id} title={t(`hr.card.group.${group.id}`)}>
                          <CardFacts rows={group.rows} />
                        </FormSection>
                      ))}
                    </div>
                  )}
                </div>
              </section>
            )}

            {tab === 'card' && <ProbationBlock card={current} />}

            {/* A dismissed card is read-only: the server refuses the statement (`card_read_only`). */}
            {/* Hidden on the other tabs, not unmounted: a tab switch must not drop unsaved ticks. */}
            {!dismissed && (
              <div hidden={tab !== 'card'}>
              <section className="lf-card" aria-labelledby="hr-employee-deductions-title">
                <div className="lf-card__head">
                  <h3 className="lf-card__title" id="hr-employee-deductions-title">
                    {t('hr.hiring.deductions.title')}
                  </h3>
                </div>
                <div className="lf-card__body lf-form">
                  {/* The statement of the tax deductions is a form of the card (the data lives there); the
                      form of the step 4 of the hiring is the same one (the forms of the steps live in the
                      panel of the hiring). */}
                  {/* Only a card read by this mount fills the form; a failed read has the banner with the
                      retry above the tabs. */}
                  {fresh ? (
                    <HrDeductionsForm
                      cardId={current.record_id}
                      card={current as unknown as Record<string, unknown>}
                      onSaved={() => void card.refetch()}
                      onDirtyChange={setStatementDirty}
                    />
                  ) : (
                    <QueryStateBoundary state={card.isError ? 'success' : 'loading'}>{null}</QueryStateBoundary>
                  )}
                </div>
              </section>
              </div>
            )}

            {leaveSeen && (
              <div hidden={tab !== 'leave'}>
                <HrLeaveTab key={current.record_id} cardId={current.record_id} working={current.status === 'working'} readOnly={current.status === 'dismissed'} />
              </div>
            )}

            {/* The labour contract of the card (REQ-941 part 4, SR-21, BP-HR-32): the form of the terms of
                the contract, read and written through the two employee routes of the server. A dismissed
                card and an archived card are read-only: the server refuses the write (`card_read_only`),
                so the form shows the values and no save. */}
            {contractSeen && (
              <div hidden={tab !== 'contract'}>
                <HrContractTab cardId={current.record_id} readOnly={dismissed || archived} />
              </div>
            )}

            {dismissalSeen && (
              <div hidden={tab !== 'dismissal'}>
                {current.status === 'working' ? (
                  <HrDismissalTab
                    key={`${current.record_id}:${initialDismissalType ?? ''}`}
                    cardId={current.record_id}
                    initialType={initialDismissalType}
                    onDirtyChange={setDismissalDirty}
                  />
                ) : (
                  /* A card that is not working has nobody to dismiss. The "New order" menu of the
                     register opens this tab directly, so the pane says why it is empty instead of
                     showing nothing (the owner checklist 13: a dead screen explains itself). */
                  <p className="lf-hint" data-testid="hr-employee-card-dismissal-not-working">
                    {t('hr.dismissal.notWorking')}
                  </p>
                )}
              </div>
            )}

            {tab === 'documents' && (
              <section className="lf-card" aria-labelledby="hr-employee-documents-title">
                <div className="lf-card__head">
                  <h3 className="lf-card__title" id="hr-employee-documents-title">
                    {t('hr.employees.documents.title')}
                  </h3>
                  {/* The menu of the kinds the company offers ("New document"), built from the registry
                      of the server (T-5096): the kinds of the company's list whose start is a draft.
                      A company that offers no such kind has no button: a button that opens nothing is
                      a dead button (the owner checklist 13). A dismissed card is read-only, so it
                      offers none. While the registry loads there is no button either. */}
                  {!dismissed && offeredKinds.length > 0 && (
                    <NewMenu
                      label={t('hr.employees.documents.new')}
                      data-testid="hr-employee-documents-new"
                      items={offeredKinds.map(entry => ({
                        id: entry.kind,
                        label: text(`hr.orders.kind.${entry.kind}`, entry.kind),
                        onSelect: () => startDocument(entry.kind),
                      }))}
                    />
                  )}
                </div>
                <div className="lf-card__body">
                  {/* The registry of the kinds cannot be read: the menu shows nothing (a menu of
                      unknown kinds is a menu of guesses) and the section says so in one line. The
                      state is the load error of the system (rule 3 of the design system): a danger
                      banner with the retry that reads the registry again. */}
                  {kinds.isError && (
                    <div data-testid="hr-employee-documents-kinds-error">
                      <Banner
                        tone="danger"
                        action={
                          <Button variant="secondary" size="sm" onClick={() => void kinds.refetch()}>
                            {t('hr.employees.retry')}
                          </Button>
                        }
                      >
                        {t('hr.employees.documents.kindsError')}
                      </Banner>
                    </div>
                  )}
                  <QueryStateBoundary
                    state={documents.isLoading ? 'loading' : 'success'}
                    onRetry={() => void documents.refetch()}
                  >
                    {documents.isError && (
                      <Banner
                        tone="danger"
                        action={
                          <Button variant="secondary" size="sm" onClick={() => void documents.refetch()}>
                            {t('hr.employees.retry')}
                          </Button>
                        }
                      >
                        {t('hr.employees.documents.loadError')}
                      </Banner>
                    )}
                    {documents.data && (
                      <>
                        <DataTable
                          data={documents.data.items}
                          getRowId={(row: HrEmployeeDocument) => row.record_id}
                          onRowClick={(row: HrEmployeeDocument) => openDocument(row.record_id)}
                          emptyMessage={t('hr.employees.documents.empty.title')}
                          emptyText={t('hr.employees.documents.empty.text')}
                          columns={[
                            {
                              key: 'kind',
                              label: t('hr.orders.column.kind'),
                              render: (row: HrEmployeeDocument) => text(`hr.orders.kind.${row.kind}`, row.kind),
                            },
                            {
                              key: 'number',
                              label: t('hr.orders.column.number'),
                              mono: true,
                              render: (row: HrEmployeeDocument) => row.number ?? '',
                            },
                            {
                              key: 'order_date',
                              label: t('hr.orders.column.date'),
                              mono: true,
                              render: (row: HrEmployeeDocument) => formatDate(row.order_date, undefined, locale) || '—',
                            },
                            {
                              key: 'state',
                              label: t('hr.orders.column.state'),
                              render: (row: HrEmployeeDocument) => (
                                <StatusPill
                                  tone={HR_ORDER_TONES[row.state] ?? 'neutral'}
                                  data-testid={`hr-employee-document-state-${row.record_id}`}
                                >
                                  {text(`hr.orders.state.${row.state}`, row.state)}
                                </StatusPill>
                              ),
                            },
                          ]}
                        />
                        {documents.data.truncated && (
                          <TruncatedNotice messageId="hr.employees.documents.truncated" count={DOCUMENTS_LIST_CAP} />
                        )}
                      </>
                    )}
                  </QueryStateBoundary>
                </div>
              </section>
            )}

            {tab === 'history' && (
              <section className="lf-card" aria-labelledby="hr-employee-history-title">
                <div className="lf-card__head">
                  <h3 className="lf-card__title" id="hr-employee-history-title">
                    {t('hr.employees.card.historyTab')}
                  </h3>
                </div>
                <div className="lf-card__body">
                  <QueryStateBoundary
                    state={history.isLoading ? 'loading' : 'success'}
                    onRetry={() => void history.refetch()}
                  >
                    {history.isError && (
                      <Banner
                        tone="danger"
                        action={
                          <Button variant="secondary" size="sm" onClick={() => void history.refetch()}>
                            {t('hr.employees.retry')}
                          </Button>
                        }
                      >
                        {t('hr.employees.loadError')}
                      </Banner>
                    )}
                    {history.data && (
                      <>
                        <DataTable
                          data={history.data.items.map((row, index) => ({ ...row, key: `${index}` }))}
                          getRowId={row => row.key}
                          emptyMessage={t('hr.employees.history.empty')}
                          columns={[
                            {
                              key: 'actor_display_name',
                              label: t('hr.employees.history.actor'),
                              render: row => row.actor_display_name ?? '—',
                            },
                            {
                              key: 'changed_at',
                              label: t('hr.employees.history.when'),
                              render: row => formatDateTime(row.changed_at ?? null, undefined, locale),
                            },
                            {
                              key: 'field',
                              label: t('hr.employees.history.field'),
                              render: row => {
                                const id = `hr.card.field.${row.field}`
                                // A field the catalogue does not hold keeps its key: a raw key in the mono
                                // style, never a missing message.
                                return known(id) ? t(id) : <span className="mono">{row.field}</span>
                              },
                            },
                            {
                              key: 'old_value',
                              label: t('hr.employees.history.oldValue'),
                              render: row => historyValue(row.field, row.old_value),
                            },
                            {
                              key: 'new_value',
                              label: t('hr.employees.history.newValue'),
                              render: row => historyValue(row.field, row.new_value),
                            },
                          ]}
                        />
                        {history.data.truncated && <p className="lf-hint">{t('hr.employees.history.truncated')}</p>}
                      </>
                    )}
                  </QueryStateBoundary>
                </div>
              </section>
            )}
          </>
        )}
      </QueryStateBoundary>
    </>
  )
}

/** The card of an employee (HR slice H1, build row W2). `initialTab` opens the pane on a tab; the route
 *  leaves it on the card, the harness fixture of the change log opens it on the history. `onDirtyChange` tells
 *  the list that the form of the card holds an unsaved change (the Escape key belongs to the form then). */
export default function HrEmployeeCardPage({
  id,
  initialTab,
  initialDismissalType,
  onDirtyChange,
}: {
  id: string
  initialTab?: HrCardTab
  initialDismissalType?: DismissalType
  onDirtyChange?: (dirty: boolean) => void
} = { id: '' }) {
  return (
    <HrIntlProvider>
      <HrEmployeeCardInner
        id={id}
        initialTab={initialTab}
        initialDismissalType={initialDismissalType}
        onDirtyChange={onDirtyChange}
      />
    </HrIntlProvider>
  )
}
