/** HrContractTab — the labour contract form of the employee card (REQ-941 part 3, SR-21, BP-HR-32).
 *
 *  The terms of the contract of one employee: the kind, the dates, the term, the unit, the position,
 *  the salary, the probation, the work place, the working time of the company, the number of the
 *  contract and the state of its register row. It reads them through the read route of the card
 *  (`GET /employees/:id/contracts`) and writes them through the write route
 *  (`POST /employees/:id/contracts`).
 *
 *  THE SERVER IS THE AUTHORITY. The form checks the rules of the hiring form on the client too (a
 *  fixed-term contract needs an end date, an open-ended one carries none, the end is not before the
 *  start, the salary is a positive amount with two decimals, a probation of 'none' needs a typed
 *  reason, the probation dates are in order), so the officer sees the field that is wrong before the
 *  server is asked; the server refuses the same rules with 422 `field_invalid`, names the field, and
 *  the refusal stands under that field. The rules of the hiring form are COPIED here, not shared: the
 *  hiring form lives in the panel of the hiring (`HrHiringPage.tsx::ContractForm`) and a shared
 *  extraction would touch that screen and its tests (a different change). The functions to extract
 *  when that change happens: `addMonths/1` and the rules of `validate/0` below.
 *
 *  The working time of the company is READ, never typed and never sent: it is the working calendar of
 *  the year of the start date (`hrCalendarApi.year/1` carries `schedule.hours_per_day`).
 *
 *  The body of the save carries the TWELVE fields of the form and nothing else: the employee comes
 *  from the path, the number from the series of the server, the state and the row ids from the server
 *  (a body with any other key is refused with 422 `field_not_allowed`).
 *
 *  The state of the register row is a STATUS: a word and a glyph (a `StatusPill`), never colour alone
 *  (the register screen renders the same two states the same way). A read-only card says WHY it is
 *  read-only on the screen (the reason the part that mounts the tab passes, or the line of the
 *  catalogue when it passes none).
 */
import { useEffect, useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useQueryKeyTenantId } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { FormErrorSummary } from '@/components/ui/FormErrorSummary'
import { useSummaryTitle } from '@/components/ui/formMessages'
import { fieldErrorText } from '@/components/ui/formRequired'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { useToast } from '@/hooks/useToast'
import { hrApi, type HrContractTerms, type HrEmployeeContractSummary } from './hr.api'
import { hrCalendarApi, hrCalendarQueryKeys } from './hrCalendar.api'
import { useHrQueryKeys } from './hrQueryKeys'
import { HrOrgPicker } from './HrOrgPicker'
import { HrSignerField } from './HrSignerField'

/** The fields of the form, in the order of the form. */
interface ContractFields {
  kind: string
  contractDate: string
  startDate: string
  endDate: string
  unitId: string
  positionId: string
  workPlace: string
  conclusionPlace: string
  salary: string
  months: string
  from: string
  to: string
  reason: string
  /** The chosen signer; empty follows the company's Signers list (T-5366). */
  signerId: string
}

const EMPTY_FIELDS: ContractFields = {
  kind: '',
  contractDate: '',
  startDate: '',
  endDate: '',
  unitId: '',
  positionId: '',
  workPlace: '',
  conclusionPlace: '',
  salary: '',
  months: '',
  from: '',
  to: '',
  reason: '',
  signerId: '',
}

/** The field of the form that each field of the server names (the server names the fields of its own
 *  body: `contract_date`, `unit_id`, `probation_months`, ...). */
const SERVER_FIELD: Record<string, keyof ContractFields> = {
  kind: 'kind',
  contract_date: 'contractDate',
  start_date: 'startDate',
  end_date: 'endDate',
  unit_id: 'unitId',
  position_id: 'positionId',
  work_place: 'workPlace',
  conclusion_place: 'conclusionPlace',
  salary: 'salary',
  probation_months: 'months',
  probation_from: 'from',
  probation_to: 'to',
  probation_reason: 'reason',
  signer_id: 'signerId',
}

/** The label of each field of the form: the labels of the hiring form, reused (the two forms show the
 *  same terms). */
const FIELD_LABEL: Record<keyof ContractFields, string> = {
  kind: 'hr.hiring.contract.kind',
  contractDate: 'hr.hiring.contract.contractDate',
  startDate: 'hr.hiring.contract.startDate',
  endDate: 'hr.hiring.contract.endDate',
  unitId: 'hr.hiring.contract.unit',
  positionId: 'hr.hiring.contract.position',
  workPlace: 'hr.hiring.contract.workPlace',
  conclusionPlace: 'hr.hiring.contract.conclusionPlace',
  salary: 'hr.hiring.contract.salary',
  months: 'hr.hiring.contract.probationMonths',
  from: 'hr.hiring.contract.probationFrom',
  to: 'hr.hiring.contract.probationTo',
  reason: 'hr.hiring.contract.probationReason',
  signerId: 'hr.signer.field',
}

/** The name (or id) of the control of each field, in the order of the form: the summary of the wrong fields
 *  finds the control by it. */
const CONTROL_NAME: [keyof ContractFields, string][] = [
  ['kind', 'hr-contract-kind'],
  ['contractDate', 'hr-contract-contract-date'],
  ['startDate', 'hr-contract-start-date'],
  ['endDate', 'hr-contract-end-date'],
  ['unitId', 'hr-contract-unit'],
  ['positionId', 'hr-contract-position'],
  ['workPlace', 'hr-contract-work-place'],
  ['conclusionPlace', 'hr-contract-conclusion-place'],
  ['salary', 'hr-contract-salary'],
  ['months', 'hr-contract-probation-months'],
  ['from', 'hr-contract-probation-from'],
  ['to', 'hr-contract-probation-to'],
  ['reason', 'hr-contract-probation-reason'],
  ['signerId', 'hr-signer'],
]

/** The states of the labour contract register row (the labels of the register screen). */
const STATE_LABEL: Record<string, string> = {
  valid: 'hr.registers.state.valid',
  ended: 'hr.registers.state.ended',
}

/** The tone of the pill of the state of the register row (the same two states and the same two tones
 *  as the register screen, `HrRegistersPage.tsx`): the word carries the meaning, the colour only
 *  supports it. */
const STATE_TONE: Record<string, StatusTone> = {
  valid: 'success',
  ended: 'neutral',
}

/** The same day of the month, N months later (the proposal of the end of the probation, the rule of
 *  the hiring form). */
function addMonths(iso: string, months: number): string {
  const [y, m, d] = iso.split('-').map(Number)
  if (!y || !m || !d) return ''
  const total = y * 12 + (m - 1) + months
  const year = Math.floor(total / 12)
  const month = (total % 12) + 1
  // The last day of the month: a probation that starts on the 31st ends on the last day of the month after.
  const last = new Date(Date.UTC(year, month, 0)).getUTCDate()
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${year}-${pad(month)}-${pad(Math.min(d, last))}`
}

/** The number of days between two dates (the second one after the first). */
function daysBetween(fromIso: string, toIso: string): number {
  const from = Date.parse(`${fromIso}T00:00:00Z`)
  const to = Date.parse(`${toIso}T00:00:00Z`)
  if (Number.isNaN(from) || Number.isNaN(to)) return 0
  return Math.round((to - from) / 86_400_000)
}

/** The period between two dates: the years, the months and the days.
 *
 *  The whole months come first: the start advanced by that many months (the last day of a short
 *  month clamps the day, as `addMonths/1` does) must not pass the end, so the days of the rest are
 *  never negative. An end before the start is not a period at all: the form refuses it and the line
 *  shows nothing. */
function termOf(startIso: string, endIso: string): { years: number; months: number; days: number } | null {
  const [sy, sm, sd] = startIso.split('-').map(Number)
  const [ey, em, ed] = endIso.split('-').map(Number)
  if (!sy || !sm || !sd || !ey || !em || !ed) return null
  if (endIso < startIso) return null
  let months = (ey - sy) * 12 + (em - sm)
  while (months > 0 && addMonths(startIso, months) > endIso) months -= 1
  const anchor = addMonths(startIso, months)
  const days = daysBetween(anchor, endIso)
  return { years: Math.floor(months / 12), months: months % 12, days }
}

/** The year of a date; the year of today when the date is empty (the working calendar is read for the
 *  year of the start date of the contract). */
function yearOf(iso: string): number {
  const found = /^(\d{4})/.exec(iso)
  return found ? Number(found[1]) : new Date().getFullYear()
}

/** The terms of the contract as the server answers them: the fields of the form. An empty contract is
 *  an empty form, not an error. */
function fromContract(contract: Partial<HrContractTerms> & { state?: string }): ContractFields {
  const months = Number(contract.probation_months ?? 0)
  return {
    kind: contract.kind ?? '',
    contractDate: contract.contract_date ?? '',
    startDate: contract.start_date ?? '',
    endDate: contract.end_date ?? '',
    unitId: contract.unit_id ?? '',
    positionId: contract.position_id ?? '',
    workPlace: contract.work_place ?? '',
    conclusionPlace: contract.conclusion_place ?? '',
    salary: contract.salary === undefined ? '' : String(contract.salary),
    // A contract without a probation carries the months 0: the form shows no probation.
    months: months > 0 ? String(months) : '',
    from: contract.probation_from ?? '',
    to: contract.probation_to ?? '',
    reason: contract.probation_reason ?? '',
    signerId: contract.signer_id ?? '',
  }
}

/** The body of the save: the twelve fields of the form and nothing else. */
function bodyOf(fields: ContractFields): HrContractTerms {
  const hasProbation = fields.months.trim() !== ''
  return {
    // Empty follows the list: the key is sent only for a chosen signer.
    ...(fields.signerId ? { signer_id: fields.signerId } : {}),
    kind: fields.kind,
    contract_date: fields.contractDate,
    start_date: fields.startDate,
    end_date: fields.kind === 'fixed_term' ? fields.endDate : '',
    unit_id: fields.unitId,
    position_id: fields.positionId,
    work_place: fields.workPlace,
    conclusion_place: fields.conclusionPlace,
    salary: fields.salary.trim(),
    probation_months: hasProbation ? Number(fields.months) : 0,
    probation_from: hasProbation ? fields.from : '',
    probation_to: hasProbation ? fields.to : '',
    probation_reason: hasProbation ? '' : fields.reason,
  }
}

/** The refusal of the server: the status, the code it names and the field it names. The codes of the
 *  module that carry no extension member name themselves in `detail`, the ones that do name
 *  themselves in `reason` (the shape of the card screen, `web/src/modules/hr/hrEmployees.api.ts`). */
function refusalOf(err: unknown): { status?: number; code: string; field?: string } {
  const e = err as { status?: number; details?: Record<string, unknown> } | null | undefined
  const details = e?.details ?? {}
  const reason = typeof details['reason'] === 'string' ? details['reason'] : ''
  const detail = typeof details['detail'] === 'string' ? details['detail'] : ''
  const field = typeof details['field'] === 'string' ? details['field'] : undefined
  return { status: e?.status, code: reason || detail, field }
}

/** The line of the refusal: a code of the server names its own line, a status names its own. */
function refusalLine(err: unknown): string {
  const { status, code } = refusalOf(err)
  if (status === 403) return 'hr.contract.card.refusal.forbidden'
  if (status === 404) return 'hr.contract.card.refusal.notFound'
  if (code === 'card_read_only') return 'hr.contract.card.refusal.cardReadOnly'
  if (code === 'contract_already_posted') return 'hr.contract.card.refusal.alreadyPosted'
  return 'hr.contract.card.refusal.failed'
}

/** The line of a READ that failed: the permission and the missing card keep their own line, every other
 *  failure is the load error of the form (the contract of the card could not be read). */
function loadLine(err: unknown): string {
  const { status } = refusalOf(err)
  if (status === 403) return 'hr.contract.card.refusal.forbidden'
  if (status === 404) return 'hr.contract.card.refusal.notFound'
  return 'hr.contract.card.loadError'
}

/** The props of the tab. */
export interface HrContractTabProps {
  cardId: string
  readOnly?: boolean
  /** Why the card is read-only (owner checklist item 23: a disabled action says why on the screen).
   *  The part that mounts the tab passes the reason it knows (an archived card, a missing right);
   *  without one the tab says that the card is read-only. */
  readOnlyReason?: string
}

/** The tab of the labour contract of one employee card.
 *
 *  The form is keyed by the card: a card that changes starts a form again, so the terms of one card
 *  never reach the contract of the next one (the card page is a list-detail: the selected card changes
 *  under the tab). */
export function HrContractTab(props: HrContractTabProps): React.ReactElement {
  return <HrContractForm key={props.cardId} {...props} />
}

/** The form of the labour contract of one card (the tab renders it keyed by the card). */
function HrContractForm({
  cardId,
  readOnly = false,
  readOnlyReason,
}: HrContractTabProps): React.ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()
  const tenantId = useQueryKeyTenantId()
  const toast = useToast()
  const org = useHrOrgOptions(keys)

  const [fields, setFields] = useState<ContractFields>(EMPTY_FIELDS)
  const [errors, setErrors] = useState<Record<string, string>>({})
  const [formError, setFormError] = useState<string | null>(null)
  /** The count of the refused saves of the form: after each one the summary takes the focus. 0 shows no
   *  summary. */
  const [refusedSaves, setRefusedSaves] = useState(0)
  const formRef = useRef<HTMLFormElement>(null)
  const summaryRef = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (refusedSaves > 0) summaryRef.current?.focus()
  }, [refusedSaves])
  /** The officer has written something: a read that arrives then does not overwrite the form. */
  const [typed, setTyped] = useState(false)
  /** The officer has written the length of the probation or its start: the end is proposed then. */
  const [probationTouched, setProbationTouched] = useState(false)
  /** The officer has corrected the start of the probation: the start date of the contract does not
   *  move it any more. */
  const [fromTouched, setFromTouched] = useState(false)
  /** The officer has corrected the end of the probation: the proposal of the system never overwrites
   *  a corrected value. */
  const [toTouched, setToTouched] = useState(false)

  const contract = useQuery({
    queryKey: keys.employeeContract(cardId),
    queryFn: () => hrApi.employeeContract(cardId),
    retry: false,
  })

  // The form opens with the terms of the contract of the card; an empty contract is an empty form.
  useEffect(() => {
    if (!contract.data || typed) return
    const stored = fromContract(contract.data.contract)
    setFields(stored)
    setProbationTouched(false)
    // A contract read from the server keeps its own probation dates: the start of the probation is
    // the start date only while the two are the same, and the end of the probation is the proposal
    // of the system only while it is the proposed one. A corrected value is never overwritten.
    setFromTouched(stored.from !== '' && stored.from !== stored.startDate)
    setToTouched(stored.to !== '' && stored.to !== addMonths(stored.from, Number(stored.months)))
  }, [contract.data, typed])

  /** The working time of the company: the working calendar of the year of the start date (the year of
   *  today while the start date is empty). It is shown, never typed and never sent. */
  const year = yearOf(fields.startDate)
  const calendar = useQuery({
    queryKey: hrCalendarQueryKeys.year(tenantId, year),
    queryFn: () => hrCalendarApi.year(year),
    retry: false,
  })
  const hours = calendar.data?.schedule.hours_per_day

  /** The end of the probation is proposed: the same day of the month, the length after. The proposal
   *  belongs to the officer: a contract read from the server keeps the end it carries. */
  useEffect(() => {
    if (!probationTouched || toTouched || fields.months === '' || fields.from === '') return
    const length = Number(fields.months)
    if (!Number.isInteger(length) || length <= 0) return
    setFields(prev => ({ ...prev, to: addMonths(prev.from, length) }))
  }, [probationTouched, fields.months, fields.from, toTouched])

  function setField<K extends keyof ContractFields>(key: K, value: ContractFields[K]): void {
    setFields(prev => ({ ...prev, [key]: value }))
    setTyped(true)
  }

  /** The rules of the save (the rules of the hiring form). The error of a field stands next to the
   *  field the officer wrote in. */
  function validate(): Record<string, string> {
    const found: Record<string, string> = {}
    if (fields.kind === '') found.kind = t('hr.hiring.contract.kindRequired')
    if (fields.contractDate.trim() === '') found.contractDate = t('hr.hiring.contract.dateRequired')
    if (fields.startDate.trim() === '') found.startDate = t('hr.hiring.contract.startDateRequired')
    if (fields.unitId === '') found.unitId = t('hr.hiring.contract.unitRequired')
    if (fields.positionId === '') found.positionId = t('hr.hiring.contract.positionRequired')

    if (fields.kind === 'fixed_term' && fields.endDate.trim() === '') {
      found.endDate = t('hr.hiring.contract.endDateRequired')
    }
    if (fields.kind === 'open_ended' && fields.endDate.trim() !== '') {
      found.endDate = t('hr.hiring.contract.endDateNotAllowed')
    }
    if (fields.kind !== '' && fields.endDate.trim() !== '' && fields.startDate.trim() !== '') {
      if (fields.endDate < fields.startDate) found.endDate = t('hr.hiring.contract.endDateBeforeStart')
    }

    const amount = fields.salary.trim()
    if (amount === '') {
      found.salary = t('hr.hiring.contract.salaryRequired')
    } else if (!/^\d+(\.\d{1,2})?$/.test(amount) || Number(amount) <= 0) {
      found.salary = t('hr.hiring.contract.salaryInvalid')
    }

    if (fields.months.trim() === '') {
      if (fields.reason.trim() === '') found.reason = t('hr.hiring.contract.probationReasonRequired')
    } else {
      const length = Number(fields.months)
      if (!Number.isInteger(length) || length <= 0) {
        found.months = t('hr.hiring.contract.probationMonthsInvalid')
      } else {
        if (fields.from.trim() === '') found.from = t('hr.hiring.contract.probationDatesRequired')
        if (fields.to.trim() === '') found.to = t('hr.hiring.contract.probationDatesRequired')
        if (fields.from.trim() !== '' && fields.to.trim() !== '' && fields.from > fields.to) {
          found.to = t('hr.hiring.contract.probationDates')
        }
      }
    }
    return found
  }

  const save = useMutation({
    mutationFn: () => hrApi.saveEmployeeContract(cardId, bodyOf(fields)),
    onSuccess: (summary: HrEmployeeContractSummary) => {
      toast.success(t('hr.contract.card.saved', { number: summary.number ?? '' }))
      setFields(fromContract(summary.contract))
      setErrors({})
      setFormError(null)
      setRefusedSaves(0)
      // The contract and the card are one: the status of the card follows the contract.
      void queryClient.invalidateQueries({ queryKey: keys.employeeContract(cardId) })
      void queryClient.invalidateQueries({ queryKey: keys.employee(cardId) })
    },
    onError: (err: unknown) => {
      setRefusedSaves(0)
      const { code, field } = refusalOf(err)
      const key = field ? SERVER_FIELD[field] : undefined
      if (code === 'field_invalid' && key) {
        // The server names the field: the refusal stands under that field.
        setErrors({ [key]: t('hr.contract.card.refusal.field', { field: t(FIELD_LABEL[key]) }) })
        setFormError(null)
        return
      }
      setErrors({})
      setFormError(t(refusalLine(err)))
    },
  })

  function submit(event: React.FormEvent): void {
    event.preventDefault()
    const found = validate()
    setErrors(found)
    if (Object.keys(found).length > 0) {
      setRefusedSaves(count => count + 1)
      return
    }
    setRefusedSaves(0)
    save.mutate()
  }

  /** A failed read of the units or of the positions leaves a picker nobody can answer: the form says so. */
  const orgUnavailable = org.unitsUnavailable || org.positionsUnavailable
  const retryOrg = (): void => {
    void queryClient.invalidateQueries({ queryKey: keys.orgUnits() })
    void queryClient.invalidateQueries({ queryKey: keys.orgPositions() })
  }

  /** The units of the picker: the active ones and the unit the contract names. A unit that was retired
   *  after the contract was written is still the unit of that contract, so the card shows its name
   *  (the server refuses a retired unit for a NEW contract). */
  const unitOptions = org.units.filter(u => u.active || u.id === fields.unitId)
  /** The positions of the picker: the active ones of the chosen unit and the position the contract
   *  names (a position that was retired, or that belongs to a unit that was retired, is still shown). */
  const positionOptions = org.positions.filter(
    p => (p.active && p.unitId === fields.unitId) || p.id === fields.positionId,
  )
  /** The warning of a long probation: a warning, never a refusal. */
  const warning =
    fields.months.trim() !== '' && Number(fields.months) > 3 ? t('hr.hiring.contract.probationWarning') : null

  /** The term of the contract: the period between the two dates, or the words of an open-ended one.
   *  An end before the start is not a period: the line stays empty (the form refuses the dates). */
  function termText(): string {
    if (fields.kind === 'open_ended') return t('hr.contract.card.term.openEnded')
    if (fields.kind !== 'fixed_term') return ''
    const span = termOf(fields.startDate, fields.endDate)
    if (!span) return ''
    const parts: string[] = []
    if (span.years > 0) parts.push(t('hr.contract.card.term.years', { count: span.years }))
    if (span.months > 0) parts.push(t('hr.contract.card.term.months', { count: span.months }))
    if (span.days > 0) parts.push(t('hr.contract.card.term.days', { count: span.days }))
    if (parts.length === 0) parts.push(t('hr.contract.card.term.days', { count: span.days }))
    return parts.join(' ')
  }

  /** The wrong fields of the form, in its order, for the summary at its top. */
  const wrong = CONTROL_NAME.flatMap(([key, name]) =>
    errors[key] ? [{ name, text: fieldErrorText(t(FIELD_LABEL[key]), errors[key]) }] : [],
  )
  const summaryTitle = useSummaryTitle(wrong.length)

  // A read that failed with nothing read yet replaces the form (the officer cannot fill a form of
  // unknown terms); a failed read BEHIND a form that is already on the screen does not: the officer
  // keeps what he wrote.
  if (contract.isError && !contract.data) {
    const line = loadLine(contract.error)
    // Only a read that FAILED can be read again: a refused read (403, 404) is not retried.
    const retryable = line === 'hr.contract.card.loadError'
    return (
      <div data-testid="hr-contract-tab">
        <Banner
          tone="danger"
          action={
            retryable ? (
              <Button
                variant="secondary"
                size="sm"
                onClick={() => void contract.refetch()}
                data-testid="hr-contract-retry"
              >
                {t('hr.contract.card.retry')}
              </Button>
            ) : undefined
          }
        >
          {t(line)}
        </Banner>
      </div>
    )
  }

  // The values the register row stores stay only while a save keeps them: the same signer and date.
  const snapshot = contract.data?.signer_snapshot
  const savedFields = contract.data ? fromContract(contract.data.contract) : null
  const signerUnchanged =
    savedFields !== null &&
    fields.contractDate === savedFields.contractDate &&
    fields.signerId === savedFields.signerId
  const number = contract.data?.number ?? null
  const state = contract.data?.state ?? null

  return (
    <QueryStateBoundary state={contract.isLoading ? 'loading' : 'success'} onRetry={() => void contract.refetch()}>
      <section className="lf-card lf-hr-contract" aria-labelledby="hr-contract-title">
        <div className="lf-card__head">
          <h3 className="lf-card__title" id="hr-contract-title">
            {t('hr.contract.card.title')}
          </h3>
        </div>
        <div className="lf-card__body">
        <form ref={formRef} className="lf-form" onSubmit={submit} data-testid="hr-contract-form" noValidate>
          {readOnly && (
            <p className="lf-hint" role="status" data-testid="hr-contract-readonly">
              {readOnlyReason ?? t('hr.contract.card.readOnly')}
            </p>
          )}
          {formError && (
            <div data-testid="hr-contract-error">
              <Banner tone="danger">{formError}</Banner>
            </div>
          )}
          {refusedSaves > 0 && wrong.length > 0 && (
            <div ref={summaryRef} tabIndex={-1} data-testid="hr-contract-summary">
              <FormErrorSummary title={summaryTitle} errors={wrong} formRef={formRef} />
            </div>
          )}
          <FormSection title={t('hr.contract.card.group.contract')}>
            <FormRow>
              <Select
                name="hr-contract-kind"
                required
                label={t('hr.hiring.contract.kind')}
                value={fields.kind}
                onChange={value => {
                  setField('kind', value)
                  // The end date belongs to a fixed-term contract only.
                  if (value !== 'fixed_term') setField('endDate', '')
                }}
                error={errors.kind}
                disabled={readOnly}
                width="m"
                data-testid="hr-contract-kind"
                options={[
                  { value: '', label: t('hr.hiring.contract.chooseKind') },
                  { value: 'open_ended', label: t('hr.hiring.contract.kind.openEnded') },
                  { value: 'fixed_term', label: t('hr.hiring.contract.kind.fixedTerm') },
                ]}
              />
              <DateField
                label={t('hr.hiring.contract.contractDate')}
                id="hr-contract-contract-date"
                required
                requiredMark
                value={fields.contractDate}
                onChange={value => setField('contractDate', value)}
                error={errors.contractDate}
                disabled={readOnly}
                data-testid="hr-contract-contract-date"
              />
            </FormRow>
            <FormRow>
              <DateField
                label={t('hr.hiring.contract.startDate')}
                id="hr-contract-start-date"
                required
                requiredMark
                value={fields.startDate}
                onChange={value => {
                  setField('startDate', value)
                  // The start of the probation follows the start date until the officer writes it.
                  if (!fromTouched) {
                    setField('from', value)
                    setProbationTouched(true)
                  }
                }}
                error={errors.startDate}
                disabled={readOnly}
                data-testid="hr-contract-start-date"
              />
              {/* The end date belongs to a fixed-term contract. A contract that carries one with an
                  open-ended kind shows the field anyway: the officer has to see what is refused. */}
              {(fields.kind === 'fixed_term' || fields.endDate !== '') && (
                <DateField
                  label={t('hr.hiring.contract.endDate')}
                  id="hr-contract-end-date"
                  required={fields.kind === 'fixed_term'}
                  requiredMark={fields.kind === 'fixed_term'}
                  value={fields.endDate}
                  onChange={value => setField('endDate', value)}
                  error={errors.endDate}
                  disabled={readOnly}
                  data-testid="hr-contract-end-date"
                />
              )}
            </FormRow>
            <p className="lf-hint" data-testid="hr-contract-term">
              {termText() ? t('hr.contract.card.term', { term: termText() }) : ''}
            </p>
          </FormSection>
          <FormSection title={t('hr.contract.card.group.work')}>
            {orgUnavailable && (
              <Banner
                tone="danger"
                action={
                  <Button variant="secondary" size="sm" onClick={retryOrg} data-testid="hr-contract-org-retry">
                    {t('hr.contract.card.retry')}
                  </Button>
                }
              >
                {[
                  org.unitsUnavailable ? t('hr.hiring.contract.unitsUnavailable') : null,
                  org.positionsUnavailable ? t('hr.hiring.contract.positionsUnavailable') : null,
                ]
                  .filter(Boolean)
                  .join(' ')}
              </Banner>
            )}
            {(org.unitsTruncated || org.positionsTruncated) && (
              <p className="lf-hint" data-testid="hr-contract-org-limited">
                {t('hr.employees.options.truncated', { units: org.units.length, positions: org.positions.length })}
              </p>
            )}
            <FormRow>
              <HrOrgPicker
                kind="unit"
                name="hr-contract-unit"
                label={t('hr.hiring.contract.unit')}
                required
                value={fields.unitId}
                onChange={value => {
                  setField('unitId', value)
                  setField('positionId', '')
                }}
                options={unitOptions}
                ready={!org.loading && !org.unitsUnavailable}
                error={errors.unitId}
                disabled={readOnly}
              />
              <HrOrgPicker
                kind="position"
                name="hr-contract-position"
                label={t('hr.hiring.contract.position')}
                required
                value={fields.positionId}
                onChange={value => setField('positionId', value)}
                options={positionOptions}
                ready={!org.loading && !org.positionsUnavailable}
                needsUnit={fields.unitId === '' && fields.positionId === ''}
                error={errors.positionId}
                disabled={readOnly}
              />
            </FormRow>
            <FormRow>
              <Field label={t('hr.hiring.contract.workPlace')} error={errors.workPlace} width="m">
                <input
                  id="hr-contract-work-place"
                  value={fields.workPlace}
                  onChange={e => setField('workPlace', e.target.value)}
                  disabled={readOnly}
                  data-testid="hr-contract-work-place"
                />
              </Field>
              <Field
                label={t('hr.hiring.contract.conclusionPlace')}
                error={errors.conclusionPlace}
                hint={t('hr.hiring.contract.conclusionPlaceHint')}
                width="m"
              >
                <input
                  id="hr-contract-conclusion-place"
                  value={fields.conclusionPlace}
                  onChange={e => setField('conclusionPlace', e.target.value)}
                  disabled={readOnly}
                  data-testid="hr-contract-conclusion-place"
                />
              </Field>
            </FormRow>
            {/* The working time of the company: read, never typed. A read of the calendar that fails
                says so on its own line and offers the read again (a company with no working time and
                a company whose calendar could not be read are not the same thing). */}
            <div className="lf-hint" data-testid="hr-contract-working-time">
              {calendar.isError ? (
                <>
                  {t('hr.contract.card.workingTimeUnavailable')}{' '}
                  <Button
                    variant="secondary"
                    size="sm"
                    onClick={() => void calendar.refetch()}
                    data-testid="hr-contract-calendar-retry"
                  >
                    {t('hr.contract.card.retry')}
                  </Button>
                </>
              ) : hours === undefined ? (
                ''
              ) : (
                t('hr.contract.card.workingTime', { hours })
              )}
            </div>
          </FormSection>
          <FormSection title={t('hr.contract.card.group.pay')}>
            <FormRow>
              <Field label={t('hr.hiring.contract.salary')} error={errors.salary} required width="m">
                <input
                  id="hr-contract-salary"
                  value={fields.salary}
                  onChange={e => setField('salary', e.target.value)}
                  disabled={readOnly}
                  data-testid="hr-contract-salary"
                />
              </Field>
              <Field label={t('hr.hiring.contract.probationMonths')} error={errors.months} width="m">
                <input
                  id="hr-contract-probation-months"
                  value={fields.months}
                  onChange={e => {
                    setProbationTouched(true)
                    setField('months', e.target.value)
                  }}
                  disabled={readOnly}
                  data-testid="hr-contract-probation-months"
                />
              </Field>
            </FormRow>
            {fields.months.trim() !== '' && (
              <FormRow>
                <DateField
                  label={t('hr.hiring.contract.probationFrom')}
                  id="hr-contract-probation-from"
                  required
                  requiredMark
                  value={fields.from}
                  onChange={value => {
                    setFromTouched(true)
                    setProbationTouched(true)
                    setField('from', value)
                  }}
                  error={errors.from}
                  disabled={readOnly}
                  data-testid="hr-contract-probation-from"
                />
                <DateField
                  label={t('hr.hiring.contract.probationTo')}
                  id="hr-contract-probation-to"
                  required
                  requiredMark
                  value={fields.to}
                  onChange={value => {
                    setToTouched(true)
                    setField('to', value)
                  }}
                  error={errors.to}
                  disabled={readOnly}
                  data-testid="hr-contract-probation-to"
                />
              </FormRow>
            )}
            {fields.months.trim() === '' && (
              <FormRow>
                <Field label={t('hr.hiring.contract.probationReason')} error={errors.reason} required width="m">
                  <input
                    id="hr-contract-probation-reason"
                    value={fields.reason}
                    onChange={e => setField('reason', e.target.value)}
                    disabled={readOnly}
                    data-testid="hr-contract-probation-reason"
                  />
                </Field>
              </FormRow>
            )}
            {warning && (
              <p className="lf-hint" role="status" data-testid="hr-contract-probation-warning">
                {warning}
              </p>
            )}
          </FormSection>
          <FormSection title={t('hr.contract.card.group.signer')}>
            <HrSignerField
              cardId={cardId}
              date={fields.contractDate}
              author={contract.data?.contract_id ? (contract.data.drafted_by ?? '') : undefined}
              value={fields.signerId}
              onChange={value => setField('signerId', value)}
              approved={readOnly && Boolean(contract.data?.signer_snapshot) && !(snapshot?.none && contract.data?.source === 'card')}
              disabled={readOnly}
              stored={readOnly || (signerUnchanged && !snapshot?.none) ? snapshot : null}
              byDate={signerUnchanged && Boolean(contract.data?.register_row_id) && !snapshot}
              storedName={signerUnchanged ? contract.data?.signer_name : undefined}
            />
            {errors.signerId && <Banner tone="danger">{errors.signerId}</Banner>}
          </FormSection>
          <p className="lf-hint" data-testid="hr-contract-number">
            {t('hr.contract.card.number', { number: number ?? t('hr.contract.card.number.empty') })}
          </p>
          {/* The state of the register row is a STATUS: a word and a glyph, never colour alone. */}
          <p className="lf-hint" data-testid="hr-contract-state">
            {t('hr.contract.card.state')}{' '}
            {state ? (
              <StatusPill tone={STATE_TONE[state] ?? 'neutral'} data-testid="hr-contract-state-pill">
                {t(STATE_LABEL[state] ?? 'hr.contract.card.state.other')}
              </StatusPill>
            ) : (
              t('hr.contract.card.state.empty')
            )}
          </p>
          {!readOnly && (
            <div className="lf-btn-row">
              <Button
                variant="primary"
                type="submit"
                loading={save.isPending}
                disabled={orgUnavailable}
                data-testid="hr-contract-save"
              >
                {t('hr.contract.card.save')}
              </Button>
            </div>
          )}
        </form>
        </div>
      </section>
    </QueryStateBoundary>
  )
}

export default HrContractTab
