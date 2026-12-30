/** HrHiringPage — one hiring process (HR slice H3, build row B8; design `docs/bp/hr/h3-hiring.md` 3 and 7,
 *  BP-HR-31). The five steps in order, the state of each and the step that is open.
 *
 *  It is the PANEL of the hirings list, not a page of its own (the rule 2a of the design system: one record
 *  is read and written in the pane of the list; the owner rule of 15 Dec 2026: no separate page for a
 *  hiring). The forms of the steps live inside the panel too: the application form of step 1, the labour
 *  contract of step 2, the tax-deduction ticks of step 4 and the personal sheet of the candidate of step 5
 *  (the personal sheet is the card itself, so the form of the card is the form of the step; the probation
 *  block is on the employee card).
 *
 *  The open step is done with one action: the form of the step (1, 2 and 4), or, for a step without a form
 *  here (3 and 5), the button that completes the step (the server refuses when the evidence of the step is
 *  missing). A step may also be marked not needed with a typed reason (A-3); the hiring order
 *  refuses it, because a hiring without it is not a hiring.
 *
 *  The personal sheet of step 5 is the one exception: the form of the step writes the card of the candidate
 *  (the route of the card screen) and the button of the step closes the hiring, because the server asks for
 *  no proof of this step (REQ-953, the open point 1 of its entry: the step does not close only on a written
 *  personal sheet).
 *
 *  The card of the candidate is never shown here: it belongs to the employee card screen, and this slice
 *  builds only the hiring. No masking, no encryption, no reveal action, no read log (D-277, postponed).
 */
import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DateField } from '@/components/ui/DateField'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { useHrQueryKeys } from './hrQueryKeys'
import { useHrOrgOptions, type HrOrgOption } from '@/hooks/useHrOrgOptions'
import { useToast } from '@/hooks/useToast'
import { fetchAllRecords } from '@/lib/entities/fetchAllRecords'
import { parentsOf } from '@/lib/entities/pickerOptions'
import type { EntityQueryFilterClause, EntityRecord } from '@/types/api'
import { hrApi, type HrContractApproved, type HrHiring, type HrHiringStep } from './hr.api'
import HrDeductionsForm, { useFreshCardRead } from './HrDeductionsForm'
import { HrOrgPicker } from './HrOrgPicker'
import HrEmployeeForm, { HR_CARD_FIELDS, type HrEmployeeValues, type HrFieldSpec } from './HrEmployeeForm'
import { hrEmployeesApi, hrRefusal, hrRefusalId, hrFieldRefusalId, type HrCard } from './hrEmployees.api'
import { formatDate } from '@/i18n/format'

/** The states of a hiring and the tone of their pill. */
const TONES: Record<string, StatusTone> = {
  open: 'current',
  closed: 'neutral',
  cancelled: 'danger',
  error: 'danger',
}

/** The states of a step and the tone of their pill. */
const STEP_TONES: Record<string, StatusTone> = {
  done: 'success',
  open: 'current',
  not_needed: 'neutral',
  pending: 'neutral',
}

/** The refusal the server names in the problem detail; the code is its own word. */
function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: string; reason?: string } } | null | undefined
  if (e?.status === 403) return 'hr.hiring.refusal.failed'
  const known = [
    'step_not_current',
    'step_evidence_missing',
    'already_hiring',
    'step_required',
    'field_invalid',
    'definition_not_active',
    'hiring_not_open',
    'hiring_order_approved',
  ]
  // The refusals of the module name their code in `detail`; the ones that carry an extension member name
  // it in `reason` (the cancel of a hiring with an approved order names the order there).
  const code = [e?.details?.detail, e?.details?.reason].find(d => d && known.includes(d))
  if (code) return `hr.hiring.refusal.${code}`
  return 'hr.hiring.refusal.failed'
}

/** The statement form of step 4. The write replaces all nine ticks, so the form is shown only after the card
 *  was read: it opens with the statement the card already carries, never blank over stored ticks. */
function DeductionsStep({
  hiring,
  onSaved,
  onDirtyChange,
}: {
  hiring: HrHiring
  onSaved: () => void
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const keys = useHrQueryKeys()
  const cardId = hiring.employee_id ?? ''
  const card = useQuery({
    queryKey: keys.employee(cardId),
    queryFn: () => hrEmployeesApi.read(cardId),
    enabled: cardId !== '',
    retry: false,
    refetchOnMount: 'always',
  })

  // A cached card may be older than the statement: the form waits for a successful read of this mount.
  const fresh = useFreshCardRead(card)

  if (card.isError && !fresh) {
    return (
      <Banner
        tone="danger"
        action={
          <Button variant="secondary" size="sm" onClick={() => void card.refetch()}>
            {intl.formatMessage({ id: 'hr.hirings.retry' })}
          </Button>
        }
      >
        {intl.formatMessage({ id: 'hr.employees.loadError' })}
      </Banner>
    )
  }

  const loaded = fresh ? card.data : undefined
  return (
    <QueryStateBoundary state={loaded ? 'success' : 'loading'}>
      {loaded && (
        <HrDeductionsForm
          cardId={cardId}
          hiringId={hiring.id}
          card={loaded as unknown as Record<string, unknown>}
          title={intl.formatMessage({ id: 'hr.hiring.deductions.title' })}
          onSaved={onSaved}
          onDirtyChange={onDirtyChange}
        />
      )}
    </QueryStateBoundary>
  )
}

/** The value of a field of the personal sheet as the card carries it: a value the card does not carry is an
 *  empty field, and a flag the card does not carry is an unticked one. */
function sheetValue(card: HrCard | undefined, field: HrFieldSpec): string | boolean {
  const raw = (card as unknown as Record<string, unknown> | undefined)?.[field.key]
  if (field.kind === 'bool') return raw === true
  if (raw === undefined || raw === null) return ''
  return String(raw)
}

/** The values of the whole sheet, in the order of the fields of the card. */
function sheetValues(card: HrCard | undefined): HrEmployeeValues {
  const next: HrEmployeeValues = {}
  for (const field of HR_CARD_FIELDS) next[field.key] = sheetValue(card, field)
  return next
}

/** Two values of the sheet are the same when they carry the same text or the same flag. */
function sameValue(a: string | boolean | undefined, b: string | boolean | undefined): boolean {
  return String(a ?? '') === String(b ?? '')
}

/** The personal sheet of the candidate (step 5, BP-HR-31; REQ-953): the nineteen fields of the card in the
 *  order of the sheet, prefilled with the values the card carries.
 *
 *  The form is the component of the card (`HrEmployeeForm`), not a second copy of the nineteen fields: the
 *  officer fills the same form he fills on the card screen, and the sheet is written through the route of
 *  the card (`PATCH /api/v1/modules/hr/employees/:id`). The step itself is closed with the button of the
 *  step (the server asks for no proof of this step, `Letflow.Modules.Hr.HiringProcess.evidence/5`), so a
 *  sheet that is not written does not keep the hiring open.
 *
 *  The refusal of the server stands under the field that caused it (the pattern of the card form: the errors
 *  map of the form); a refusal that names no field of the form (the org keys of the card, a read-only card,
 *  a missing permission) stands in the banner of the section. */
function PersonalSheetStep({
  hiring,
  onDirtyChange,
}: {
  hiring: HrHiring
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()
  const toast = useToast()
  const cardId = hiring.employee_id ?? ''

  const card = useQuery({
    queryKey: keys.employee(cardId),
    queryFn: () => hrEmployeesApi.read(cardId),
    enabled: cardId !== '',
    retry: false,
    refetchOnMount: 'always',
  })

  // A cached card may be older than the sheet: the form waits for a successful read of this mount (the form
  // of the statement of the tax deductions waits the same way).
  const fresh = useFreshCardRead(card)

  /** The values the form was filled with, and the values the officer typed since. */
  const [seed, setSeed] = useState<HrEmployeeValues>({})
  const [values, setValues] = useState<HrEmployeeValues>({})
  const [seen, setSeen] = useState<HrCard | undefined>(undefined)

  /** What the officer has typed and not sent: the pane of the list keeps the Escape key while it does. */
  const dirty = HR_CARD_FIELDS.some(field => !sameValue(values[field.key], seed[field.key]))
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  // A newer card (a refetch after a save) fills a form the officer has not touched; a touched one keeps
  // what was typed.
  const current = fresh ? card.data : undefined
  if (current !== undefined && current !== seen) {
    setSeen(current)
    if (!dirty) {
      const next = sheetValues(current)
      setSeed(next)
      setValues(next)
    }
  }

  const change = (key: string, value: string | boolean): void => {
    setValues(previous => ({ ...previous, [key]: value }))
  }

  const save = useMutation({
    mutationFn: () => {
      // The body of the write is the fields the officer changed: the server keeps every other field of the
      // card as it is (`Letflow.Modules.Hr.Cards.update/4` merges the body into the stored card).
      const attrs: Record<string, unknown> = {}
      for (const field of HR_CARD_FIELDS) {
        const value = values[field.key]
        if (sameValue(value, seed[field.key])) continue
        attrs[field.key] = value
      }
      return hrEmployeesApi.update(cardId, attrs)
    },
    onSuccess: answer => {
      toast.success(t('hr.hiring.personalSheet.saved'))
      // The warning of the same names (A-31) is a warning, not a refusal.
      if ((answer.warnings ?? []).includes('same_full_name')) {
        toast.warning(t('hr.employees.warning.sameFullName'))
      }
      // What was sent is what the card carries now.
      setSeed(values)
      void queryClient.invalidateQueries({ queryKey: keys.employee(cardId) })
      void queryClient.invalidateQueries({ queryKey: keys.employeeHistory(cardId) })
      void queryClient.invalidateQueries({ queryKey: keys.employeesAll() })
    },
  })

  /** The refusal of the server under the field it names, when the form carries that field. */
  const refusal = hrRefusal(save.error)
  const errors: Record<string, string> = {}
  if (refusal.field && HR_CARD_FIELDS.some(field => field.key === refusal.field)) {
    errors[refusal.field] = t(hrFieldRefusalId(save.error))
  }
  /** A refusal that names no field of the form stands in the banner: the reason of the server, when it names
   *  one the officer can act on, and the sentence of the refused save. */
  const specific = hrRefusalId(save.error)
  const refused =
    save.isError && Object.keys(errors).length === 0
      ? [t('hr.hiring.personalSheet.refused'), specific === 'hr.employees.refusal.failed' ? '' : t(specific)]
          .filter(Boolean)
          .join(' ')
      : null

  if (cardId === '') {
    return <Banner tone="danger">{t('hr.employees.notFound')}</Banner>
  }

  if (card.isError && !fresh) {
    const status = (card.error as { status?: number } | null | undefined)?.status
    return (
      <Banner
        tone="danger"
        action={
          status === 404 ? undefined : (
            <Button variant="secondary" size="sm" onClick={() => void card.refetch()}>
              {intl.formatMessage({ id: 'hr.hirings.retry' })}
            </Button>
          )
        }
      >
        {status === 404
          ? intl.formatMessage({ id: 'hr.employees.notFound' })
          : intl.formatMessage({ id: 'hr.employees.loadError' })}
      </Banner>
    )
  }

  const loaded = fresh ? card.data : undefined
  return (
    <QueryStateBoundary state={loaded ? 'success' : 'loading'}>
      {loaded && (
        <FormSection title={t('hr.hiring.personalSheet.title')}>
          <HrEmployeeForm values={values} onChange={change} errors={errors} disabled={save.isPending} />
          {refused && <Banner tone="danger">{refused}</Banner>}
          <div className="lf-btn-row">
            <Button
              variant="primary"
              onClick={() => save.mutate()}
              loading={save.isPending}
              data-testid="hr-hiring-personal-sheet-save"
            >
              {t('hr.hiring.personalSheet.save')}
            </Button>
          </div>
        </FormSection>
      )}
    </QueryStateBoundary>
  )
}

/** The text of a field of a record of another module (the department and the position). */
function textOf(record: EntityRecord, key: string): string {
  const value = record.field_values[key]
  return typeof value === 'string' ? value : ''
}

/** One option of the unit or the position picker of the application: the name and the code apart. */
function orgOption(record: EntityRecord, parents?: string): HrOrgOption {
  const name = textOf(record, 'name')
  const code = textOf(record, 'code')
  return { id: record.record_id, label: name || code, name, code: code || undefined, parents, active: true }
}

const ACTIVE: EntityQueryFilterClause = { field: 'active', op: 'eq', value: true }

/** The approval of the labour contract (BP-HR-32, the gap analysis P-13): shown once the contract step is done.
 *  The hiring names the contract of its card (`contract_id`: the generic entity query hides every HR type, so
 *  the hiring is the only place the screen learns it), and one button approves it; the server gives it its
 *  number and posts it to the contract register. A second approval is refused by the server with its own word. */
function ContractApprove({ hiring }: { hiring: HrHiring }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const contractId = hiring.contract_id ?? null
  const [approved, setApproved] = useState<HrContractApproved | null>(null)
  const [refusal, setRefusal] = useState<string | null>(null)
  const approve = useMutation({
    mutationFn: (id: string) => hrApi.approveContract(id),
    onSuccess: (res) => {
      setApproved(res)
      setRefusal(null)
      toast.success(t('hr.hiring.contractApprove.done', { number: res.number ?? '' }))
    },
    onError: (err) => {
      const detail = (err as { details?: { detail?: string } } | null)?.details?.detail
      setRefusal(
        detail === 'contract_already_approved'
          ? 'hr.hiring.contractApprove.refusal.contract_already_approved'
          : 'hr.hiring.contractApprove.failed',
      )
    },
  })

  return (
    <FormSection title={t('hr.hiring.contractApprove.title')}>
      {contractId === null && <Banner tone="danger">{t('hr.hiring.contractApprove.missing')}</Banner>}
      {refusal && <Banner tone="danger">{t(refusal)}</Banner>}
      {approved ? (
        <p role="status" data-testid="hr-hiring-contract-approved">
          {approved.number
            ? t('hr.hiring.contractApprove.done', { number: approved.number })
            : t('hr.hiring.contractApprove.approved')}
        </p>
      ) : (
        <>
          <p className="lf-hint">{t('hr.hiring.contractApprove.hint')}</p>
          <div className="lf-btn-row">
            <Button
              variant="primary"
              onClick={() => contractId !== null && approve.mutate(contractId)}
              loading={approve.isPending}
              disabled={contractId === null}
              data-testid="hr-hiring-contract-approve"
            >
              {t('hr.hiring.contractApprove.submit')}
            </Button>
          </div>
        </>
      )}
    </FormSection>
  )
}

/** The application form of step 1: the candidate (the card) and the completion of the step. */
function ApplicationForm({
  hiring,
  onCreated,
  onDirtyChange,
}: {
  hiring: HrHiring
  onCreated: () => void
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()
  const toast = useToast()

  const [surname, setSurname] = useState('')
  const [name, setName] = useState('')
  const [patronymic, setPatronymic] = useState('')
  const [gender, setGender] = useState('')
  const [personnelNumber, setPersonnelNumber] = useState('')
  const [unitId, setUnitId] = useState('')
  const [positionId, setPositionId] = useState('')
  const [personnelError, setPersonnelError] = useState<string | null>(null)
  const [sameName, setSameName] = useState(false)

  /** The departments and the positions of the company: the card of the candidate belongs to a unit. */
  const refs = useQuery({
    queryKey: keys.orgRefs(),
    queryFn: async () => {
      const [units, positions] = await Promise.all([
        fetchAllRecords('org_unit', [ACTIVE]),
        fetchAllRecords('org_position', [ACTIVE]),
      ])
      return { units, positions }
    },
    retry: false,
  })

  const unitRows = refs.data?.units ?? []
  const unitParents = parentsOf('org_unit', unitRows)
  const units = unitRows.map((u) => orgOption(u, unitParents(u.record_id)))
  const positions = (refs.data?.positions ?? [])
    .filter((p) => textOf(p, 'org_unit_id') === unitId)
    .map((p) => orgOption(p))

  /** What the officer has typed and not sent: the pane of the list keeps the Escape key while it does (a
   *  close would drop the application). */
  const dirty = [surname, name, patronymic, gender, personnelNumber, unitId, positionId].some(
    value => value.trim() !== '',
  )
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  const create = useMutation({
    mutationFn: async () => {
      const candidate = await hrApi.createCandidate({
        surname,
        name,
        patronymic,
        gender,
        status: 'candidate',
        code: personnelNumber,
        org_unit_id: unitId,
        ...(positionId ? { position_id: positionId } : {}),
      })
      const finished = await hrApi.completeHiringStep(hiring.id, 'application', {
        employee_id: candidate.record_id,
      })
      return { hiring: finished, warnings: candidate.warnings ?? [] }
    },
    onSuccess: (result) => {
      // The warning of the same names (A-31) is not a refusal: the card is created and the screen
      // says that another card of the company carries the same names.
      setSameName(result.warnings.includes('same_full_name'))
      toast.success(t('hr.hiring.application.created'))
      void queryClient.invalidateQueries({ queryKey: keys.all() })
      onCreated()
    },
  })

  const submit = (): void => {
    if (personnelNumber.trim() === '') {
      setPersonnelError(t('hr.hiring.application.personnelRequired'))
      return
    }
    setPersonnelError(null)
    create.mutate()
  }

  const warning = create.isSuccess && sameName ? t('hr.hiring.application.sameName') : null

  return (
    <FormSection title={t('hr.hiring.application.title')}>
      <FormRow>
        <Field label={t('hr.hiring.application.surname')} width="m">
          <input
            id="hr-hiring-surname"
            value={surname}
            onChange={(e) => setSurname(e.target.value)}
            data-testid="hr-hiring-surname"
          />
        </Field>
        <Field label={t('hr.hiring.application.name')} width="m">
          <input
            id="hr-hiring-name"
            value={name}
            onChange={(e) => setName(e.target.value)}
            data-testid="hr-hiring-name"
          />
        </Field>
        <Field label={t('hr.hiring.application.patronymic')} width="m">
          <input
            id="hr-hiring-patronymic"
            value={patronymic}
            onChange={(e) => setPatronymic(e.target.value)}
            data-testid="hr-hiring-patronymic"
          />
        </Field>
      </FormRow>
      <FormRow>
        <Select
          name="hr-hiring-gender"
          label={t('hr.hiring.application.gender')}
          value={gender}
          onChange={setGender}
          width="s"
          options={[
            { value: '', label: t('hr.hiring.application.gender.choose') },
            { value: 'female', label: t('hr.hiring.application.gender.female') },
            { value: 'male', label: t('hr.hiring.application.gender.male') },
          ]}
        />
        <Field label={t('hr.hiring.application.personnelNumber')} error={personnelError ?? undefined} width="s">
          <input
            id="hr-hiring-personnel-number"
            value={personnelNumber}
            onChange={(e) => setPersonnelNumber(e.target.value)}
            data-testid="hr-hiring-personnel-number"
          />
        </Field>
      </FormRow>
      <FormRow>
        <HrOrgPicker
          kind="unit"
          name="hr-hiring-unit"
          label={t('hr.hiring.application.unit')}
          value={unitId}
          // The position of the old unit does not stay in a new unit (`position_not_in_unit`).
          onChange={(value) => {
            setUnitId(value)
            setPositionId('')
          }}
          options={units}
          ready={refs.data !== undefined}
        />
        <HrOrgPicker
          kind="position"
          name="hr-hiring-position"
          label={t('hr.hiring.application.position')}
          value={positionId}
          onChange={setPositionId}
          options={positions}
          ready={refs.data !== undefined}
          needsUnit={unitId === ''}
        />
      </FormRow>
      {refs.isError && <Banner tone="danger">{t('hr.hiring.application.unitsUnavailable')}</Banner>}
      {create.isError && <Banner tone="danger">{t(refusalId(create.error))}</Banner>}
      {warning && (
        <p className="lf-hint" data-testid="hr-hiring-same-name">
          {warning}
        </p>
      )}
      <div className="lf-btn-row">
        <Button
          variant="primary"
          onClick={submit}
          loading={create.isPending}
          data-testid="hr-hiring-application-submit"
        >
          {t('hr.hiring.application.submit')}
        </Button>
      </div>
    </FormSection>
  )
}

/** One step of the hiring: its name, its state and the reason of a step that is not needed. */
function StepRow({ step, t }: { step: HrHiringStep; t: (id: string) => string }) {
  return (
    <div className="lf-form__row" data-testid={`hr-hiring-step-${step.step}`}>
      <span>{t(`hr.hiring.step.${step.step}`)}</span>
      <StatusPill tone={STEP_TONES[step.state] ?? 'neutral'}>{t(`hr.hiring.stepState.${step.state}`)}</StatusPill>
      {step.reason ? <span className="lf-hint">{step.reason}</span> : null}
    </div>
  )
}

/** The same day of the month, N months later (the proposal of the end of the probation, design 5). */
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

/** The labour contract of the hiring (step 2, build row B9; BP-HR-32): the fields of the contract, the rules
 *  of the save and the completion of the step.
 *
 *  The server writes the contract and completes the step with it (`Letflow.Modules.Hr.Hiring.save_contract/4`).
 *  The rules of the save are checked here too, so the officer sees the field that is wrong before the server
 *  is asked; the server refuses the same rules (`Letflow.Modules.Hr.ContractRules`): a fixed-term contract
 *  needs an end date, an open-ended one must not carry it, the salary is a positive amount and the probation
 *  dates are in order. A probation longer than three months is a WARNING, never a refusal (design 5). */
function ContractForm({
  hiring,
  onSaved,
  onDirtyChange,
}: {
  hiring: HrHiring
  onSaved: () => void
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()
  const toast = useToast()
  const org = useHrOrgOptions(useHrQueryKeys())

  const [kind, setKind] = useState('')
  const [contractDate, setContractDate] = useState('')
  const [startDate, setStartDate] = useState('')
  const [endDate, setEndDate] = useState('')
  const [unitId, setUnitId] = useState('')
  const [positionId, setPositionId] = useState('')
  const [workPlace, setWorkPlace] = useState('')
  const [salary, setSalary] = useState('')
  const [months, setMonths] = useState('')
  const [from, setFrom] = useState('')
  /** The start of the probation follows the start date until the officer writes it. */
  const [fromTouched, setFromTouched] = useState(false)
  const [to, setTo] = useState('')
  /** The officer may correct the end of the probation: a corrected value is never overwritten by the
   *  proposal of the system. */
  const [toTouched, setToTouched] = useState(false)
  const [reason, setReason] = useState('')
  const [errors, setErrors] = useState<Record<string, string>>({})

  const positions = org.positions.filter(p => p.unitId === unitId)
  /** A failed read of the units or of the positions leaves a picker nobody can answer: the form says so. */
  const orgUnavailable = org.unitsUnavailable || org.positionsUnavailable
  const retryOrg = (): void => {
    void queryClient.invalidateQueries({ queryKey: keys.orgUnits() })
    void queryClient.invalidateQueries({ queryKey: keys.orgPositions() })
  }

  /** The start of the probation is the start of the contract, unless the officer writes another date. */
  const changeStartDate = (value: string): void => {
    setStartDate(value)
    if (!fromTouched) setFrom(value)
  }

  /** The end of the probation is proposed: the same day of the month, the length after. */
  useEffect(() => {
    if (toTouched || months === '' || from === '') return
    const length = Number(months)
    if (!Number.isInteger(length) || length <= 0) return
    setTo(addMonths(from, length))
  }, [months, from, toTouched])

  /** What the officer has typed and not sent: the pane of the list keeps the Escape key while it does. */
  const dirty = [
    kind,
    contractDate,
    startDate,
    endDate,
    unitId,
    positionId,
    workPlace,
    salary,
    months,
    from,
    to,
    reason,
  ].some(value => value.trim() !== '')
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  /** The rules of the save. The error of a field stands next to the field the officer wrote in. */
  function validate(): Record<string, string> {
    const found: Record<string, string> = {}
    if (kind === '') found.kind = t('hr.hiring.contract.kindRequired')
    if (contractDate.trim() === '') found.contractDate = t('hr.hiring.contract.dateRequired')
    if (startDate.trim() === '') found.startDate = t('hr.hiring.contract.startDateRequired')
    if (unitId === '') found.unitId = t('hr.hiring.contract.unitRequired')
    if (positionId === '') found.positionId = t('hr.hiring.contract.positionRequired')

    if (kind === 'fixed_term' && endDate.trim() === '') found.endDate = t('hr.hiring.contract.endDateRequired')
    if (kind === 'open_ended' && endDate.trim() !== '') found.endDate = t('hr.hiring.contract.endDateNotAllowed')
    if (kind !== '' && endDate.trim() !== '' && startDate.trim() !== '' && endDate < startDate) {
      found.endDate = t('hr.hiring.contract.endDateBeforeStart')
    }

    const amount = salary.trim()
    if (amount === '') {
      found.salary = t('hr.hiring.contract.salaryRequired')
    } else if (!/^\d+(\.\d{1,2})?$/.test(amount) || Number(amount) <= 0) {
      found.salary = t('hr.hiring.contract.salaryInvalid')
    }

    if (months.trim() === '') {
      if (reason.trim() === '') found.probationReason = t('hr.hiring.contract.probationReasonRequired')
    } else {
      const length = Number(months)
      if (!Number.isInteger(length) || length <= 0) {
        found.probationMonths = t('hr.hiring.contract.probationMonthsInvalid')
      } else {
        if (from.trim() === '') found.probationFrom = t('hr.hiring.contract.probationDatesRequired')
        if (to.trim() === '') found.probationTo = t('hr.hiring.contract.probationDatesRequired')
        if (from.trim() !== '' && to.trim() !== '' && from > to) {
          found.probationTo = t('hr.hiring.contract.probationDates')
        }
      }
    }
    return found
  }

  const save = useMutation({
    mutationFn: () =>
      hrApi.saveContract(hiring.id, {
        kind,
        contract_date: contractDate,
        start_date: startDate,
        end_date: kind === 'fixed_term' ? endDate : '',
        unit_id: unitId,
        position_id: positionId,
        work_place: workPlace,
        salary: salary.trim(),
        probation_months: months.trim() === '' ? 0 : Number(months),
        probation_from: months.trim() === '' ? '' : from,
        probation_to: months.trim() === '' ? '' : to,
        probation_reason: months.trim() === '' ? reason : '',
      }),
    onSuccess: () => {
      toast.success(t('hr.hiring.contract.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.all() })
      onSaved()
    },
    onError: (err: unknown) => setErrors({ form: t(refusalId(err)) }),
  })

  const submit = (): void => {
    const found = validate()
    setErrors(found)
    if (Object.keys(found).length > 0) return
    save.mutate()
  }

  /** The warning of a long probation: a warning, never a refusal (design 5). */
  const warning =
    months.trim() !== '' && Number(months) > 3 ? t('hr.hiring.contract.probationWarning') : null

  return (
    <FormSection title={t('hr.hiring.contract.title')}>
      <FormRow>
        <Select
          name="hr-hiring-contract-kind"
          label={t('hr.hiring.contract.kind')}
          value={kind}
          onChange={value => {
            setKind(value)
            // The end date belongs to a fixed-term contract only and its field leaves the screen.
            if (value !== 'fixed_term') setEndDate('')
          }}
          error={errors.kind}
          width="m"
          options={[
            { value: '', label: t('hr.hiring.contract.chooseKind') },
            { value: 'open_ended', label: t('hr.hiring.contract.kind.openEnded') },
            { value: 'fixed_term', label: t('hr.hiring.contract.kind.fixedTerm') },
          ]}
        />
        <DateField
          label={t('hr.hiring.contract.contractDate')}
          value={contractDate}
          onChange={setContractDate}
          error={errors.contractDate}
        />
      </FormRow>
      <FormRow>
        <DateField
          label={t('hr.hiring.contract.startDate')}
          value={startDate}
          onChange={changeStartDate}
          error={errors.startDate}
        />
        {kind === 'fixed_term' && (
          <DateField
            label={t('hr.hiring.contract.endDate')}
            value={endDate}
            onChange={setEndDate}
            error={errors.endDate}
          />
        )}
      </FormRow>
      {orgUnavailable && (
        <Banner
          tone="danger"
          action={
            <Button variant="secondary" size="sm" onClick={retryOrg} data-testid="hr-hiring-contract-org-retry">
              {t('hr.hirings.retry')}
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
        <p className="lf-hint" data-testid="hr-hiring-contract-org-limited">
          {t('hr.employees.options.truncated', { units: org.units.length, positions: org.positions.length })}
        </p>
      )}
      <FormRow>
        <HrOrgPicker
          kind="unit"
          name="hr-hiring-contract-unit"
          label={t('hr.hiring.contract.unit')}
          error={errors.unitId}
          value={unitId}
          onChange={value => {
            setUnitId(value)
            setPositionId('')
          }}
          options={org.units.filter(u => u.active)}
          ready={!org.loading && !org.unitsUnavailable}
        />
        <HrOrgPicker
          kind="position"
          name="hr-hiring-contract-position"
          label={t('hr.hiring.contract.position')}
          error={errors.positionId}
          value={positionId}
          onChange={setPositionId}
          options={positions.filter(p => p.active)}
          ready={!org.loading && !org.positionsUnavailable}
          needsUnit={unitId === ''}
        />
      </FormRow>
      <FormRow>
        <Field label={t('hr.hiring.contract.workPlace')} width="m">
          <input
            id="hr-hiring-contract-work-place"
            value={workPlace}
            onChange={e => setWorkPlace(e.target.value)}
            data-testid="hr-hiring-contract-work-place"
          />
        </Field>
        {/* The salary and the months of the probation are `m`: their errors are longer than a narrow
            field, and the error of a narrow field runs past the card (the CSS of the design system lets
            the error of an `s` field be wider than the field itself). */}
        <Field label={t('hr.hiring.contract.salary')} error={errors.salary} width="m">
          <input
            id="hr-hiring-contract-salary"
            value={salary}
            onChange={e => setSalary(e.target.value)}
            data-testid="hr-hiring-contract-salary"
          />
        </Field>
      </FormRow>
      <FormRow>
        <Field label={t('hr.hiring.contract.probationMonths')} error={errors.probationMonths} width="m">
          <input
            id="hr-hiring-contract-probation-months"
            value={months}
            onChange={e => setMonths(e.target.value)}
            data-testid="hr-hiring-contract-probation-months"
          />
        </Field>
      </FormRow>
      {months.trim() !== '' && (
        <FormRow>
          <DateField
            label={t('hr.hiring.contract.probationFrom')}
            value={from}
            onChange={value => {
              setFromTouched(true)
              setFrom(value)
            }}
            error={errors.probationFrom}
          />
          <DateField
            label={t('hr.hiring.contract.probationTo')}
            value={to}
            onChange={value => {
              setToTouched(true)
              setTo(value)
            }}
            error={errors.probationTo}
          />
        </FormRow>
      )}
      {months.trim() === '' && (
        <FormRow>
          <Field label={t('hr.hiring.contract.probationReason')} error={errors.probationReason} width="m">
            <input
              id="hr-hiring-contract-probation-reason"
              value={reason}
              onChange={e => setReason(e.target.value)}
              data-testid="hr-hiring-contract-probation-reason"
            />
          </Field>
        </FormRow>
      )}
      {warning && (
        <p className="lf-hint" role="status" data-testid="hr-hiring-contract-probation-warning">
          {warning}
        </p>
      )}
      {errors.form && <Banner tone="danger">{errors.form}</Banner>}
      <div className="lf-btn-row">
        <Button
          variant="primary"
          onClick={submit}
          loading={save.isPending}
          disabled={orgUnavailable}
          data-testid="hr-hiring-contract-submit"
        >
          {t('hr.hiring.contract.submit')}
        </Button>
      </div>
    </FormSection>
  )
}

export default function HrHiringPage({
  hiringId,
  onDirtyChange,
}: {
  hiringId: string
  onDirtyChange?: (dirty: boolean) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const keys = useHrQueryKeys()
  const toast = useToast()
  const [reason, setReason] = useState('')
  const [showReason, setShowReason] = useState(false)
  /** The refusal of the server under the field of the reason (the rule 3 of the design system: a write
   *  error stands next to the field the officer wrote in). */
  const [reasonError, setReasonError] = useState<string | null>(null)
  /** The cancel of a hiring that will not happen (T-4587): the reason is required and the section opens
   *  only when the officer asks for it. */
  const [showCancel, setShowCancel] = useState(false)
  const [cancelReason, setCancelReason] = useState('')
  const [cancelError, setCancelError] = useState<string | null>(null)
  /** What the application form of the open step holds and has not sent. */
  const [formDirty, setFormDirty] = useState(false)

  /** The pane of the list keeps the Escape key while the panel holds something unsent (a close would drop
   *  it): the typed application of the step, the typed reason of a step marked not needed or the typed
   *  reason of the cancel. */
  const dirty = formDirty || reason.trim() !== '' || cancelReason.trim() !== ''
  useEffect(() => {
    onDirtyChange?.(dirty)
    return () => onDirtyChange?.(false)
  }, [dirty, onDirtyChange])

  const hiring = useQuery({
    queryKey: keys.hiring(hiringId),
    queryFn: () => hrApi.hiring(hiringId),
    retry: false,
  })

  const loaded = hiring.data
  const openStep = loaded?.next_step ?? null

  const complete = useMutation({
    mutationFn: () => hrApi.completeHiringStep(hiringId, openStep as string, {}),
    onSuccess: () => {
      toast.success(t('hr.hiring.completed'))
      void queryClient.invalidateQueries({ queryKey: keys.all() })
      void hiring.refetch()
    },
  })

  const notNeeded = useMutation({
    mutationFn: () => hrApi.notNeededHiringStep(hiringId, openStep as string, reason),
    onSuccess: () => {
      toast.success(t('hr.hiring.notNeededSaved'))
      setShowReason(false)
      setReason('')
      setReasonError(null)
      void queryClient.invalidateQueries({ queryKey: keys.all() })
      void hiring.refetch()
    },
    onError: (err: unknown) => setReasonError(t(refusalId(err))),
  })

  /** The cancel of a hiring that will not happen (T-4587). The reason is required: the section refuses
   *  an empty reason before the request, and the server refuses it too (`field_invalid`). A hiring whose
   *  order is already approved is refused by the server (`hiring_order_approved`): the cancelling order
   *  of H2 is the way then. */
  const cancel = useMutation({
    mutationFn: () => hrApi.cancelHiring(hiringId, cancelReason.trim()),
    onSuccess: () => {
      toast.success(t('hr.hiring.cancelled'))
      setShowCancel(false)
      setCancelReason('')
      setCancelError(null)
      void queryClient.invalidateQueries({ queryKey: keys.all() })
      void hiring.refetch()
    },
    onError: (err: unknown) => setCancelError(t(refusalId(err))),
  })

  const submitCancel = (): void => {
    if (cancelReason.trim() === '') {
      setCancelError(t('hr.hiring.cancelRequired'))
      return
    }
    setCancelError(null)
    cancel.mutate()
  }

  const status = (hiring.error as { status?: number } | null | undefined)?.status
  const forbidden = hiring.isError && (status === 401 || status === 403)
  const rendererState: 'loading' | 'success' | 'permission-denied' = hiring.isLoading
    ? 'loading'
    : forbidden
      ? 'permission-denied'
      : 'success'

  return (
    <>
      <DetailHeader
        title={t('hr.hiring.title')}
        // The caption of the header names the step that is open. A hiring with no open step (it is closed)
        // carries no caption: the list shows the dash for it in the column of the step.
        path={loaded?.next_step ? t(`hr.hiring.step.${loaded.next_step}`) : undefined}
        status={
          loaded ? (
            <StatusPill tone={TONES[loaded.state] ?? 'neutral'} data-testid="hr-hiring-state">
              {t(`hr.hirings.state.${loaded.state}`)}
            </StatusPill>
          ) : undefined
        }
      />
      <QueryStateBoundary state={rendererState} onRetry={() => void hiring.refetch()}>
        {hiring.isError && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void hiring.refetch()}>
                {t('hr.hirings.retry')}
              </Button>
            }
          >
            {t('hr.hirings.loadError')}
          </Banner>
        )}
        {complete.isError && <Banner tone="danger">{t(refusalId(complete.error))}</Banner>}

        {loaded && (
          <>
            <section className="lf-card">
              <div className="lf-card__body lf-form">
                <p className="lf-hint">
                  {t('hr.hiring.started')}: <span className="mono">{formatDate(loaded.started_at, undefined, intl.locale) || '—'}</span>
                </p>
                <FormSection title={t('hr.hiring.steps')}>
                  {loaded.steps.map((step) => (
                    <StepRow key={step.step} step={step} t={t} />
                  ))}
                </FormSection>
              </div>
            </section>

            {loaded.steps.some(st => st.step === 'contract' && st.state === 'done') && loaded.employee_id && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <ContractApprove hiring={loaded} />
                </div>
              </section>
            )}

            {openStep === 'application' && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <ApplicationForm
                    hiring={loaded}
                    onCreated={() => void hiring.refetch()}
                    onDirtyChange={setFormDirty}
                  />
                </div>
              </section>
            )}

            {openStep === 'contract' && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <ContractForm
                    hiring={loaded}
                    onSaved={() => void hiring.refetch()}
                    onDirtyChange={setFormDirty}
                  />
                </div>
              </section>
            )}

            {openStep === 'deductions' && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <DeductionsStep
                    hiring={loaded}
                    onSaved={() => void hiring.refetch()}
                    onDirtyChange={setFormDirty}
                  />
                </div>
              </section>
            )}

            {openStep === 'personal_sheet' && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <PersonalSheetStep hiring={loaded} onDirtyChange={setFormDirty} />
                </div>
              </section>
            )}

            {openStep && !['application', 'contract', 'deductions'].includes(openStep) && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <div className="lf-btn-row">
                    <Button
                      variant="primary"
                      onClick={() => complete.mutate()}
                      loading={complete.isPending}
                      data-testid="hr-hiring-complete"
                    >
                      {t('hr.hiring.complete')}
                    </Button>
                  </div>
                </div>
              </section>
            )}

            {openStep && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <div className="lf-btn-row">
                    <Button
                      variant="secondary"
                      onClick={() => setShowReason(!showReason)}
                      aria-expanded={showReason}
                      aria-controls={showReason ? 'hr-hiring-not-needed-section' : undefined}
                      data-testid="hr-hiring-not-needed"
                    >
                      {t('hr.hiring.notNeeded')}
                    </Button>
                  </div>
                  {showReason && (
                    <div id="hr-hiring-not-needed-section">
                      <FormSection title={t('hr.hiring.notNeededSection')}>
                        <Field label={t('hr.hiring.notNeededReason')} error={reasonError ?? undefined} width="m">
                          <input
                            id="hr-hiring-not-needed-reason"
                            value={reason}
                            onChange={(e) => setReason(e.target.value)}
                            data-testid="hr-hiring-not-needed-reason"
                          />
                        </Field>
                        <div className="lf-btn-row">
                          <Button
                            variant="primary"
                            onClick={() => notNeeded.mutate()}
                            loading={notNeeded.isPending}
                            data-testid="hr-hiring-not-needed-confirm"
                          >
                            {t('hr.hiring.notNeededConfirm')}
                          </Button>
                        </div>
                      </FormSection>
                    </div>
                  )}
                </div>
              </section>
            )}

            {/* The cancel of a hiring that will not happen (T-4587). Only an OPEN hiring carries the
                action: a closed or a cancelled one is refused by the server (`hiring_not_open`), and a
                button that can only fail is a dead button (the owner checklist 13). */}
            {loaded.state === 'open' && (
              <section className="lf-card">
                <div className="lf-card__body lf-form">
                  <div className="lf-btn-row">
                    <Button
                      variant="secondary"
                      onClick={() => setShowCancel(!showCancel)}
                      aria-expanded={showCancel}
                      aria-controls={showCancel ? 'hr-hiring-cancel-section' : undefined}
                      data-testid="hr-hiring-cancel"
                    >
                      {t('hr.hiring.cancel')}
                    </Button>
                  </div>
                  {showCancel && (
                    <div id="hr-hiring-cancel-section">
                      <FormSection title={t('hr.hiring.cancelSection')}>
                        <Field
                          label={t('hr.hiring.cancelReason')}
                          error={cancelError ?? undefined}
                          width="m"
                        >
                          <input
                            id="hr-hiring-cancel-reason"
                            value={cancelReason}
                            onChange={(e) => setCancelReason(e.target.value)}
                            data-testid="hr-hiring-cancel-reason"
                          />
                        </Field>
                        <div className="lf-btn-row">
                          <Button
                            variant="danger"
                            onClick={submitCancel}
                            loading={cancel.isPending}
                            data-testid="hr-hiring-cancel-confirm"
                          >
                            {t('hr.hiring.cancelConfirm')}
                          </Button>
                        </div>
                      </FormSection>
                    </div>
                  )}
                </div>
              </section>
            )}

            {/* A cancelled hiring says who cancelled it, when and why (the audit entry of the cancel).
                The officer is named by the display name the server resolved: a raw id is never shown. */}
            {loaded.cancellation && (
              <section className="lf-card">
                <div className="lf-card__body lf-form" data-testid="hr-hiring-cancellation">
                  <p className="lf-hint">
                    {t('hr.hiring.cancelledAt')}
                    {': '}
                    <span className="mono">
                      {formatDate(loaded.cancellation.at, undefined, intl.locale) || '—'}
                    </span>
                    {loaded.cancellation.by_name
                      ? ` · ${t('hr.hiring.cancelledBy')}: ${loaded.cancellation.by_name}`
                      : ''}
                  </p>
                  {loaded.cancellation.reason ? (
                    <p className="lf-hint" data-testid="hr-hiring-cancellation-reason">
                      {t('hr.hiring.cancelledReason')}
                      {': '}
                      {loaded.cancellation.reason}
                    </p>
                  ) : null}
                </div>
              </section>
            )}
          </>
        )}
      </QueryStateBoundary>
    </>
  )
}
