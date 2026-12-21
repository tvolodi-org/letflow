/** HrCalendarDayForm — the form of one day of the working calendar, in the panel of the list (HR slice H9,
 *  build row H9-4; BP-HR-92 enter a day, BP-HR-93 swap, BP-HR-94 correct). The panel of the screen holds
 *  it (the design system, rule 2a: a record is written in the panel, never in a modal).
 *
 *  Three shapes of one form: a new day (date, kind, name); a swap — ONE act with two dates, the weekday that
 *  becomes a day off and the weekend day that is worked instead, which the server writes as two linked rows
 *  (`POST /working-calendar` with `second_date`); and the correction of a day that is open (`PATCH`), where a
 *  day with a linked half also shows the date of that half, which moves with it.
 *
 *  A refusal of the server is shown in the form with the message of its code (`calendarRefusalId`); nothing
 *  is changed on a refusal. The calendar holds no personal data (D-277). */
import { useEffect, useState } from 'react'
import { useMutation } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DateField } from '@/components/ui/DateField'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import {
  CALENDAR_KINDS,
  calendarRefusalId,
  hrCalendarApi,
  type CalendarDay,
  type CalendarDayBody,
  type CalendarKind,
} from './hrCalendar.api'

export interface HrCalendarDayFormProps {
  /** The day that is corrected; `null` writes a new day. */
  day: CalendarDay | null
  /** The date of the other half of the swap the day belongs to, when it has one. */
  pairDate?: string | null
  /** The form opens as a swap (a new day only). */
  swap?: boolean
  onSaved: (day: CalendarDay) => void
  onCancel: () => void
  /** Reports whether the form holds unsaved input (the panel asks before it closes). */
  onDirtyChange?: (dirty: boolean) => void
}

export function HrCalendarDayForm({ day, pairDate, swap = false, onSaved, onCancel, onDirtyChange }: HrCalendarDayFormProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const editing = day !== null
  const [date, setDate] = useState(day?.date ?? '')
  const [kind, setKind] = useState<CalendarKind>(day?.kind ?? (swap ? 'day_off_moved' : 'public_holiday'))
  const [name, setName] = useState(day?.name ?? '')
  const [isSwap, setIsSwap] = useState(swap)
  const [secondDate, setSecondDate] = useState(pairDate ?? '')
  // The partner's row may arrive after the form mounted (a deep link): seed the field when it does.
  useEffect(() => {
    if (pairDate) setSecondDate((cur) => (cur === '' ? pairDate : cur))
  }, [pairDate])
  const [showErrors, setShowErrors] = useState(false)

  const hasSecond = editing ? !!pairDate : isSwap
  const nameBlank = name.trim() === ''
  const invalid = date === '' || nameBlank || (hasSecond && secondDate === '')

  // The labels follow the half that is open: the worked-instead half carries the weekend day first.
  const ownIsWorked = editing && kind === 'worked_instead'
  const firstLabel = hasSecond ? (ownIsWorked ? 'hr.calendar.form.dateWorked' : 'hr.calendar.form.dateOff') : 'hr.calendar.column.date'
  const secondLabel = ownIsWorked ? 'hr.calendar.form.dateOff' : 'hr.calendar.form.dateWorked'

  const touch = () => onDirtyChange?.(true)

  const save = useMutation({
    mutationFn: () => {
      const body: CalendarDayBody = { date, kind, name: name.trim() }
      if (hasSecond) {
        // A correction names the partner's date only when the officer moved it: the server refuses a
        // second date equal to either half's own date, and an absent key leaves the partner where it is.
        if (!editing || secondDate !== pairDate) body.second_date = secondDate
        if (!editing) body.second_kind = 'worked_instead'
      }
      return editing ? hrCalendarApi.update(day.id as string, body) : hrCalendarApi.create(body)
    },
    onSuccess: (saved) => {
      onDirtyChange?.(false)
      onSaved(saved)
    },
  })

  const submit = (event: React.FormEvent) => {
    event.preventDefault()
    if (invalid) {
      setShowErrors(true)
      return
    }
    save.mutate()
  }

  return (
    <form onSubmit={submit} data-testid="hr-calendar-day-form" noValidate>
      {save.isError && (
        <Banner tone="danger" data-testid="hr-calendar-day-error">
          {t(calendarRefusalId(save.error))}
        </Banner>
      )}
      {!editing && (
        <Checkbox
          label={t('hr.calendar.form.swap')}
          checked={isSwap}
          onChange={(checked) => {
            setIsSwap(checked)
            setKind(checked ? 'day_off_moved' : 'public_holiday')
            touch()
          }}
          data-testid="hr-calendar-swap"
        />
      )}
      <DateField
        label={t(firstLabel)}
        value={date}
        onChange={(v) => {
          setDate(v)
          touch()
        }}
        showErrors={showErrors}
        error={showErrors && date === '' ? t('hr.calendar.form.required') : undefined}
        data-testid="hr-calendar-form-date"
      />
      {hasSecond && (
        <DateField
          label={t(secondLabel)}
          value={secondDate}
          onChange={(v) => {
            setSecondDate(v)
            touch()
          }}
          showErrors={showErrors}
          error={showErrors && secondDate === '' ? t('hr.calendar.form.required') : undefined}
          data-testid="hr-calendar-form-second-date"
        />
      )}
      <Select
        label={t('hr.calendar.column.kind')}
        width="m"
        value={kind}
        onChange={(v) => {
          setKind(v as CalendarKind)
          touch()
        }}
        disabled={editing ? hasSecond : isSwap}
        options={CALENDAR_KINDS.map((k) => ({ value: k, label: t(`hr.calendar.kind.${k}`) }))}
        name="hr-calendar-kind"
      />
      {!editing && isSwap && (
        <p className="lf-hint" data-testid="hr-calendar-kind-hint">
          {t('hr.calendar.form.kindSwapHint')}
        </p>
      )}
      <Field
        label={t('hr.calendar.column.name')}
        width="m"
        error={showErrors && nameBlank ? t('hr.calendar.form.required') : undefined}
      >
        <input
          name="hr-calendar-name"
          value={name}
          maxLength={200}
          onChange={(event) => {
            setName(event.target.value)
            touch()
          }}
          data-testid="hr-calendar-form-name"
        />
      </Field>
      <div className="lf-toolbar">
        <Button type="submit" variant="primary" disabled={save.isPending} data-testid="hr-calendar-form-save">
          {t('hr.calendar.form.save')}
        </Button>
        <Button variant="secondary" onClick={onCancel} disabled={save.isPending} data-testid="hr-calendar-form-cancel">
          {t('hr.calendar.form.cancel')}
        </Button>
      </div>
    </form>
  )
}
