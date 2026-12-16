/** HrLeaveForms — the fields and the server's preview of a leave (HR slice H5, build row H5-6; design
 *  `docs/bp/hr/h5-vacation.md` sections 1 and 2; BP-HR-51). The application on the employee card and the
 *  leave order share both: the fields (type, from, to, the pay month of an annual leave) and the lines
 *  the server computed for the draft (counted days, the holidays not counted, the balance, warnings).
 *  The screen counts nothing itself: the number of days is the server's answer. */
import type { ReactElement } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { formatDate } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { hrEmployeesApi } from './hrEmployees.api'
import { LEAVE_TYPES, type LeavePreview } from './hrLeave.api'

export interface LeaveValues {
  leave_type: string
  date_from: string
  date_to: string
  pay_month: string
}

export const EMPTY_LEAVE: LeaveValues = { leave_type: 'annual_leave', date_from: '', date_to: '', pay_month: '' }

/** The leave fields of a loaded order body. */
export function readLeaveValues(body: Record<string, unknown> | undefined): LeaveValues {
  const read = (key: keyof LeaveValues) => (typeof body?.[key] === 'string' ? String(body[key]) : EMPTY_LEAVE[key])
  return { leave_type: read('leave_type'), date_from: read('date_from'), date_to: read('date_to'), pay_month: read('pay_month') }
}

/** What the server takes of the fields: a pay month belongs to an annual leave only. */
export function leaveAttrs(v: LeaveValues): Record<string, string> {
  const out: Record<string, string> = { leave_type: v.leave_type, date_from: v.date_from, date_to: v.date_to }
  if (v.leave_type === 'annual_leave' && v.pay_month.trim() !== '') out.pay_month = v.pay_month
  return out
}

export function LeaveFields({
  values,
  onChange,
  disabled,
}: {
  values: LeaveValues
  onChange: (values: LeaveValues) => void
  disabled?: boolean
}): ReactElement {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  return (
    <>
      <Select
        label={t('hr.leave.field.type')}
        width="m"
        name="hr-leave-type"
        value={values.leave_type}
        disabled={disabled}
        options={LEAVE_TYPES.map((type) => ({ value: type, label: t(`hr.leave.type.${type}`) }))}
        onChange={(leave_type) => onChange({ ...values, leave_type })}
      />
      <DateField
        label={t('hr.leave.field.from')}
        value={values.date_from}
        disabled={disabled}
        onChange={(date_from) => onChange({ ...values, date_from })}
      />
      <DateField
        label={t('hr.leave.field.to')}
        value={values.date_to}
        disabled={disabled}
        onChange={(date_to) => onChange({ ...values, date_to })}
      />
      {values.leave_type === 'annual_leave' && (
        <Field label={t('hr.leave.field.payMonth')} width="m">
          <input
            id="hr-leave-pay-month"
            value={values.pay_month}
            disabled={disabled}
            onChange={(e) => onChange({ ...values, pay_month: e.target.value })}
          />
        </Field>
      )}
    </>
  )
}

/** The employee of a leave order, read from the card: the name and the personnel number, never the card id.
 *  The employee comes from the application the order cites, so the order screen does not edit it. */
export function LeaveOrderEmployee({ cardId }: { cardId: string }): ReactElement {
  const keys = useTenantScopedQueryKeys()
  const card = useQuery({
    queryKey: keys.hr.employee(cardId),
    queryFn: () => hrEmployeesApi.read(cardId),
    retry: false,
  })
  const state = card.isLoading ? 'loading' : card.isError ? 'fetch-failure' : 'success'
  const name = [card.data?.surname, card.data?.name, card.data?.patronymic].filter(Boolean).join(' ')
  return (
    <QueryStateBoundary state={state} columns={[{ widthPercent: 100 }]} onRetry={() => void card.refetch()}>
      <p data-testid="hr-leave-order-employee">
        {name}
        {card.data?.personnel_number && (
          <>
            {name && ' · '}
            <span className="mono">{card.data.personnel_number}</span>
          </>
        )}
      </p>
    </QueryStateBoundary>
  )
}

/** The counted days, the holidays line, the balance and the warnings of a draft. */
export function LeavePreviewLines({ preview }: { preview: LeavePreview }): ReactElement {
  const intl = useIntl()
  const locale = useUiLocale()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { count, balance } = preview
  return (
    <div data-testid="hr-leave-preview">
      {count && <p data-testid="hr-leave-days">{t('hr.leave.preview.days', { days: count.days })}</p>}
      {count && count.excluded.length > 0 && (
        <p className="lf-hint" data-testid="hr-leave-holidays">
          {t('hr.leave.preview.holidays', {
            count: count.excluded.length,
            dates: count.excluded.map((d) => formatDate(d, undefined, locale)).join(', '),
          })}
        </p>
      )}
      {balance != null && <p data-testid="hr-leave-preview-balance">{t('hr.leave.preview.balance', { days: balance })}</p>}
      {(preview.warnings ?? []).map((w) => (
        <div key={w.code} data-testid={`hr-leave-warning-${w.code}`}>
          <Banner tone="warning">
            {t(`hr.leave.warning.${w.code}`, { excess: w.excess ?? '', year: String(w.year ?? ''), balance: balance ?? '' })}
          </Banner>
        </div>
      ))}
    </div>
  )
}
