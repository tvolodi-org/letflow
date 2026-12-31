/** HrOrderForms — the order forms of the register (HR slice H6, build row H6-6; design
 *  `docs/bp/hr/h6-timesheet.md` 4.2; BP-PLATFORM-61, BP-PLATFORM-62 and BP-PLATFORM-63) and the form
 *  of the transfer order (the gap analysis P-10, BP-HR-81; design `docs/bp/hr/h8-order-transfer.md`
 *  3.1 and 3.4).
 *
 *  The three kinds of the working time are the body of an order of the HR order engine:
 *  `weekend_work` (work on a day off or a holiday, series К), `overtime` (series К) and
 *  `business_trip` (series П). The server holds them in the `body` of the order and checks them
 *  (`Letflow.Modules.Hr.TimeOrders`, T-4591): the screen writes the keys the server reads and
 *  nothing else, because the server refuses a body that carries a key it does not know
 *  (`field_invalid`). The transfer (T-4835) is the same rule: its body names the new unit, the new
 *  position and the date the move begins, and nothing else
 *  (`Letflow.Modules.Hr.Orders.check_transfer/2`).
 *
 *  The fields are the ones of the owner's sample (read in place, D-261): the work on a day off names
 *  the dates with the hours of each, the consent of the employee and the order of the payment; the
 *  overtime names the date, the hours and the payment coefficient (its consent is the BASIS of the
 *  order, the server refuses a blank basis: `consent_required`); the trip names the destination, the
 *  purpose, the dates, the daily rate and the expense lines, and the form shows the count of the
 *  calendar days of the trip.
 *
 *  The transfer names one employee, the new unit and the new position of the pickers of the org
 *  structure (the same read the employee card form uses, `useHrOrgOptions`) and the date the move
 *  begins. A retired unit or position is not offered (the server refuses it: `unit_inactive`,
 *  `position_inactive`) and a position of another unit is not offered either (`position_not_in_unit`).
 *  A read that FAILED is a danger banner with a retry (the rule 3 of the design system: a load error
 *  is a banner, never a faint hint), so the officer can read the list again without leaving the form.
 *
 *  Nothing here is masked and nothing is revealed (D-277: postponed by the owner). The values are
 *  invented (D-261).
 */
import { useRef, type ReactElement } from 'react'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { useUiMessages } from '@/components/ui/uiMessages'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { HrOrgPicker } from './HrOrgPicker'
import { useHrQueryKeys } from './hrQueryKeys'

/** The kinds this file holds the form of (the server's registry: `Letflow.Modules.Hr.OrderKinds`). */
export const TIME_ORDER_KINDS = ['weekend_work', 'overtime', 'business_trip'] as const

export type TimeOrderKind = (typeof TIME_ORDER_KINDS)[number]

/** Whether `kind` is one of the three time kinds. */
export function isTimeOrderKind(kind: string | undefined | null): kind is TimeOrderKind {
  return kind != null && (TIME_ORDER_KINDS as readonly string[]).includes(kind)
}

/** One day of the work with the hours of that day. */
export interface WorkDate {
  date: string
  hours: string
}

/** The body of the three kinds: the keys are the keys the server reads (`TimeOrders.check/3`). */
export interface TimeOrderBody {
  dates: WorkDate[]
  consent: boolean
  pay_note: string
  date: string
  hours: string
  pay_multiplier: string
  destination: string
  purpose: string
  from: string
  to: string
  daily_rate: string
  expense_lines: string
}

/** The keys of the body of each kind: a body with a key outside of them is refused (`field_invalid`). */
const BODY_KEYS: Record<TimeOrderKind, readonly (keyof TimeOrderBody)[]> = {
  weekend_work: ['dates', 'consent', 'pay_note'],
  overtime: ['date', 'hours', 'pay_multiplier'],
  business_trip: ['destination', 'purpose', 'from', 'to', 'daily_rate', 'expense_lines'],
}

/** The body the screen starts with: no value of a kind the order is not of. */
const EMPTY_BODY: TimeOrderBody = {
  dates: [],
  consent: false,
  pay_note: '',
  date: '',
  hours: '',
  pay_multiplier: '',
  destination: '',
  purpose: '',
  from: '',
  to: '',
  daily_rate: '',
  expense_lines: '',
}

/** Reads the body of a loaded order into the shape of the forms; the kinds are read apart. */
export function readTimeBody(body: Record<string, unknown> | undefined): TimeOrderBody {
  const read = (key: string): string => (typeof body?.[key] === 'string' ? String(body?.[key]) : '')
  const rawDates = body?.dates
  const dates: WorkDate[] = Array.isArray(rawDates)
    ? rawDates
        .filter((d): d is Record<string, unknown> => typeof d === 'object' && d !== null)
        .map(d => ({ date: typeof d.date === 'string' ? d.date : '', hours: typeof d.hours === 'string' ? d.hours : '' }))
    : []
  return {
    ...EMPTY_BODY,
    dates,
    consent: body?.consent === true,
    pay_note: read('pay_note'),
    date: read('date'),
    hours: read('hours'),
    pay_multiplier: read('pay_multiplier'),
    destination: read('destination'),
    purpose: read('purpose'),
    from: read('from'),
    to: read('to'),
    daily_rate: read('daily_rate'),
    expense_lines: read('expense_lines'),
  }
}

/** The body of one kind only: the keys the server reads for that kind, nothing else. */
export function bodyOfKind(kind: TimeOrderKind, body: TimeOrderBody): Record<string, unknown> {
  const out: Record<string, unknown> = {}
  for (const key of BODY_KEYS[kind]) {
    if (key === 'dates') {
      out.dates = body.dates.filter(d => d.date !== '' || d.hours !== '')
      continue
    }
    out[key] = body[key]
  }
  return out
}

/** The count of the calendar days of a trip, both ends included, or null when the period is not readable.
 *  The same rule the server counts with (`TimeOrders.trip_calendar_days/1`): the form shows the number
 *  and the server refuses a period that ends before it starts (`period_invalid`). */
export function tripDays(from: string, to: string): number | null {
  const iso = (value: string): number | null => {
    const m = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value)
    if (m == null) return null
    return Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]))
  }
  const start = iso(from)
  const end = iso(to)
  if (start == null || end == null) return null
  const diff = Math.round((end - start) / 86_400_000)
  if (diff < 0) return null
  return diff + 1
}

export interface HrOrderFormsProps {
  kind: TimeOrderKind
  body: TimeOrderBody
  /** The whole body comes back: the screen keeps it and sends the keys of the kind. */
  onChange: (body: TimeOrderBody) => void
  /** True after a save or an approval was tried: an empty required date is named under its field. */
  showMissingDates?: boolean
  /** True when the order is not a draft: the fields are closed and no date is added or removed. */
  disabled?: boolean
}

/** The props of the form of one kind: the body and the way back. */
interface FormProps {
  body: TimeOrderBody
  onChange: (body: TimeOrderBody) => void
  showMissingDates?: boolean
  disabled?: boolean
}

/** Whether a required date of the kind is empty (the dates of a work on a day off are the server's rule). */
export function hasMissingDate(kind: TimeOrderKind, body: TimeOrderBody): boolean {
  if (kind === 'overtime') return body.date === ''
  if (kind === 'business_trip') return body.from === '' || body.to === ''
  return false
}

/** The three forms: the body of the order of the kind. */
export function HrOrderForms({ kind, ...props }: HrOrderFormsProps): ReactElement {
  if (kind === 'weekend_work') return <WeekendWorkForm {...props} />
  if (kind === 'overtime') return <OvertimeForm {...props} />
  return <BusinessTripForm {...props} />
}

/** Work on a day off or a holiday: the dates with the hours of each, the consent and the payment note. */
function WeekendWorkForm({ body, onChange, disabled }: FormProps): ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const dates = body.dates.length > 0 ? body.dates : [{ date: '', hours: '' }]

  const setDates = (next: WorkDate[]): void => onChange({ ...body, dates: next })

  // A row keeps its key when a row above it is removed: the date field holds the typed text in its own
  // state, so a key by position would hand the text of the removed row to the row that moves up.
  const keys = useRef<number[]>([])
  const nextKey = useRef(0)
  while (keys.current.length < dates.length) keys.current.push(nextKey.current++)
  keys.current.length = dates.length
  const removeDate = (index: number): void => {
    keys.current.splice(index, 1)
    setDates(dates.filter((_, i) => i !== index))
  }

  return (
    <FormSection title={t('hr.order.section.weekendWork')}>
      {dates.map((day, index) => (
        <FormRow key={keys.current[index]}>
          <DateField
            disabled={disabled}
            label={t(index === 0 ? 'hr.order.field.workDate' : 'hr.order.field.nextWorkDate')}
            value={day.date}
            onChange={(value: string) =>
              setDates(dates.map((d, i) => (i === index ? { ...d, date: value } : d)))
            }
          />
          <Field label={t(index === 0 ? 'hr.order.field.workHours' : 'hr.order.field.nextWorkHours')} width="s" disabled={disabled}>
            <input
              name={`hr-order-date-${index}`}
              value={day.hours}
              onChange={e => setDates(dates.map((d, i) => (i === index ? { ...d, hours: e.target.value } : d)))}
            />
          </Field>
          {!disabled && (
            <Button
              variant="ghost"
              size="sm"
              onClick={() => removeDate(index)}
              data-testid={`hr-order-remove-date-${index}`}
            >
              <span aria-hidden="true">{t('hr.order.removeDate')}</span>
              <span className="sr-only">{t('hr.order.removeDateOf', { n: index + 1 })}</span>
            </Button>
          )}
        </FormRow>
      ))}
      {!disabled && (
        <div className="lf-btn-row">
          <Button
            variant="secondary"
            size="sm"
            onClick={() => setDates([...dates, { date: '', hours: '' }])}
            data-testid="hr-order-add-date"
          >
            {t('hr.order.addDate')}
          </Button>
        </div>
      )}
      <Checkbox
        label={t('hr.order.field.consent')}
        checked={body.consent}
        onChange={checked => onChange({ ...body, consent: checked })}
        disabled={disabled}
        data-testid="hr-order-consent"
      />
      <Field label={t('hr.order.field.payNote')} width="m" disabled={disabled}>
        <input
          id="hr-order-pay-note"
          value={body.pay_note}
          onChange={e => onChange({ ...body, pay_note: e.target.value })}
        />
      </Field>
    </FormSection>
  )
}

/** Overtime: the date, the hours and the payment coefficient. The consent is the basis of the order. */
function OvertimeForm({ body, onChange, showMissingDates, disabled }: FormProps): ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  return (
    <FormSection title={t('hr.order.section.overtime')}>
      <DateField
        disabled={disabled}
        label={t('hr.order.field.workDate')}
        value={body.date}
        error={showMissingDates && body.date === '' ? t('hr.order.refusal.dateRequired') : undefined}
        onChange={(value: string) => onChange({ ...body, date: value })}
      />
      <Field label={t('hr.order.field.workHours')} width="s" disabled={disabled}>
        <input
          id="hr-order-hours"
          value={body.hours}
          onChange={e => onChange({ ...body, hours: e.target.value })}
        />
      </Field>
      {/* A warning, not a refusal (design 4.2). The 12 hours a month half needs the time rows of the month. */}
      {Number(body.hours.replace(',', '.')) > 2 ? (
        <p className="lf-hint" role="status" data-testid="hr-order-overtime-warning">
          {t('hr.order.overtimeDayWarning')}
        </p>
      ) : null}
      <Field label={t('hr.order.field.payMultiplier')} width="s" disabled={disabled}>
        <input
          id="hr-order-pay-multiplier"
          value={body.pay_multiplier}
          onChange={e => onChange({ ...body, pay_multiplier: e.target.value })}
        />
      </Field>
    </FormSection>
  )
}

/** Business trip: the destination, the purpose, the dates with their count of days, the rate and the
 *  expense lines. */
function BusinessTripForm({ body, onChange, showMissingDates, disabled }: FormProps): ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const days = tripDays(body.from, body.to)
  return (
    <FormSection title={t('hr.order.section.businessTrip')}>
      <Field label={t('hr.order.field.destination')} width="m" disabled={disabled}>
        <input
          id="hr-order-destination"
          value={body.destination}
          onChange={e => onChange({ ...body, destination: e.target.value })}
        />
      </Field>
      <Field label={t('hr.order.field.purpose')} width="m" disabled={disabled}>
        <input
          id="hr-order-purpose"
          value={body.purpose}
          onChange={e => onChange({ ...body, purpose: e.target.value })}
        />
      </Field>
      <DateField
        disabled={disabled}
        label={t('hr.order.field.tripFrom')}
        value={body.from}
        error={showMissingDates && body.from === '' ? t('hr.order.refusal.dateRequired') : undefined}
        onChange={(value: string) => onChange({ ...body, from: value })}
      />
      <DateField
        disabled={disabled}
        label={t('hr.order.field.tripTo')}
        value={body.to}
        error={showMissingDates && body.to === '' ? t('hr.order.refusal.dateRequired') : undefined}
        onChange={(value: string) => onChange({ ...body, to: value })}
      />
      {days != null && (
        <p className="lf-hint" data-testid="hr-order-trip-days">
          {t('hr.order.tripDays', { days })}
        </p>
      )}
      <Field label={t('hr.order.field.dailyRate')} width="s" disabled={disabled}>
        <input
          id="hr-order-daily-rate"
          value={body.daily_rate}
          onChange={e => onChange({ ...body, daily_rate: e.target.value })}
        />
      </Field>
      <Field label={t('hr.order.field.expenseLines')} width="m" disabled={disabled}>
        <input
          id="hr-order-expense-lines"
          value={body.expense_lines}
          onChange={e => onChange({ ...body, expense_lines: e.target.value })}
        />
      </Field>
    </FormSection>
  )
}

/** The body of a transfer order (the gap analysis P-10, BP-HR-81): the new unit, the new position
 *  (may be empty: the employee takes no position) and the date the move begins. The keys are the
 *  keys the server reads (`Letflow.Modules.Hr.Orders.check_transfer/2`): a body with a key outside
 *  of them is refused (`field_invalid`). */
export interface TransferBody {
  new_unit_id: string
  new_position_id: string
  from_date: string
}

/** The body the transfer form starts with: nothing is filled in. */
const EMPTY_TRANSFER_BODY: TransferBody = { new_unit_id: '', new_position_id: '', from_date: '' }

/** Reads the body of a loaded transfer order into the shape of the form. */
export function readTransferBody(body: Record<string, unknown> | undefined): TransferBody {
  const read = (key: string): string => (typeof body?.[key] === 'string' ? String(body?.[key]) : '')
  return {
    ...EMPTY_TRANSFER_BODY,
    new_unit_id: read('new_unit_id'),
    new_position_id: read('new_position_id'),
    from_date: read('from_date'),
  }
}

/** The body of the transfer: the three keys the server reads, nothing else. */
export function bodyOfTransfer(body: TransferBody): Record<string, unknown> {
  return {
    new_unit_id: body.new_unit_id,
    new_position_id: body.new_position_id,
    from_date: body.from_date,
  }
}

/** Whether the transfer names no date the move begins (the server refuses it: `field_invalid`). */
export function hasMissingTransferDate(body: TransferBody): boolean {
  return body.from_date === ''
}

export interface HrTransferFormProps {
  body: TransferBody
  /** The whole body comes back: the screen keeps it and sends the keys of the kind. */
  onChange: (body: TransferBody) => void
  /** True after a save was tried: an empty date the move begins is named under its field. */
  showMissingDate?: boolean
  /** True when the order is not a draft: the fields of the form are closed. */
  disabled?: boolean
}

/** The form of a transfer order: the new unit, the new position and the date the move begins.
 *  The pickers are the read of the org structure the employee card form uses
 *  (`useHrOrgOptions`): the units of the company and the positions of the chosen unit. */
export function HrTransferForm({ body, onChange, showMissingDate, disabled }: HrTransferFormProps): ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const ui = useUiMessages()
  const keys = useHrQueryKeys()
  const org = useHrOrgOptions(keys)

  // A retired unit or position is not offered: the server refuses it (`unit_inactive`,
  // `position_inactive`).
  // The unit and the position a saved order already names stay visible, retired or not.
  const activeUnits = org.units.filter(u => u.active || u.id === body.new_unit_id)
  // The positions of the chosen unit only: a position of another unit is refused by the server
  // (`position_not_in_unit`). A list of positions that does not name its unit is shown whole (the
  // read of the screen may not carry the field); the refusal then has its own sentence.
  const positionsWithUnit = org.positions.filter(p => p.unitId !== undefined)
  const positionOptions = (positionsWithUnit.length > 0 ? positionsWithUnit : org.positions).filter(
    p =>
      p.id === body.new_position_id ||
      (p.active && (body.new_unit_id === '' || p.unitId === undefined || p.unitId === body.new_unit_id)),
  )

  return (
    <FormSection title={t('hr.transfer.section')}>
      {org.unitsUnavailable ? (
        <Banner
          tone="danger"
          action={
            <Button variant="secondary" size="sm" onClick={() => void org.retryUnits()}>
              {ui.retry}
            </Button>
          }
        >
          {t('hr.transfer.unitsUnavailable')}
        </Banner>
      ) : (
        <HrOrgPicker
          kind="unit"
          name="hr-transfer-unit"
          label={t('hr.transfer.field.newUnit')}
          value={body.new_unit_id}
          options={activeUnits}
          ready={!org.loading}
          // The position of the old unit cannot stay in a new unit: the server refuses it
          // (`position_not_in_unit`), so the picker starts empty with the new unit.
          onChange={v => onChange({ ...body, new_unit_id: v, new_position_id: '' })}
          disabled={disabled}
        />
      )}
      {org.unitsTruncated && (
        <p className="lf-hint" data-testid="hr-transfer-units-truncated">
          {t('hr.transfer.unitsTruncated')}
        </p>
      )}
      {org.positionsUnavailable ? (
        <Banner
          tone="danger"
          action={
            <Button variant="secondary" size="sm" onClick={() => void org.retryPositions()}>
              {ui.retry}
            </Button>
          }
        >
          {t('hr.transfer.positionsUnavailable')}
        </Banner>
      ) : (
        <HrOrgPicker
          kind="position"
          name="hr-transfer-position"
          label={t('hr.transfer.field.newPosition')}
          value={body.new_position_id}
          options={positionOptions}
          ready={!org.loading}
          // The position may be empty: the employee takes no position (design 3.1, D2).
          emptyChoice={t('hr.transfer.noPosition')}
          onChange={v => onChange({ ...body, new_position_id: v })}
          disabled={disabled}
        />
      )}
      {org.positionsTruncated && (
        <p className="lf-hint" data-testid="hr-transfer-positions-truncated">
          {t('hr.transfer.positionsTruncated')}
        </p>
      )}
      <DateField
        disabled={disabled}
        label={t('hr.transfer.field.fromDate')}
        value={body.from_date}
        error={showMissingDate && hasMissingTransferDate(body) ? t('hr.transfer.dateRequired') : undefined}
        onChange={(value: string) => onChange({ ...body, from_date: value })}
      />
    </FormSection>
  )
}
