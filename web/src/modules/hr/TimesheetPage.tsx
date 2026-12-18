/** TimesheetPage — HR slice H6, build row H6-4 (design docs/bp/hr/h6-timesheet.md section 4.1; BP-PLATFORM-60).
 *
 *  The month sheet of the Chief HR Officer: one row per employee who works in the month, one cell per
 *  day, the totals and the norm of the month, the legend of the codes it uses. The server derives the
 *  cells of an OPEN month at every read (the working calendar of the country and the approved orders);
 *  the officer corrects one cell with a reason, closes the month (the sheet is frozen with the codes
 *  snapshot) and reopens it with a reason that stays in its history. A closed month refuses every
 *  change. "Print" gives the sheet of the month (filled, or the empty form to fill by hand) as PDF or
 *  Word, in Russian or Kazakh; the server builds the form (build row H6-5).
 *
 *  The screen of the officer, not of the tenant administrator: the routes are guarded by `HrAccess`,
 *  a plain permission the tenant administrator may grant (D-276). Nothing here is masked or encrypted
 *  (D-277: masking, encryption, a reveal action and a read log are postponed). The people of the rows
 *  are the employees of this company; the screen invents none of them.
 *
 *  States: loading, load error with a retry, no employee in the month (empty), the sheet, the sheet of
 *  a closed month, the cell dialog (a cell to correct, a cell already corrected), the confirmation of
 *  the close with the warnings of the month, the dialog of the reopening, the history tab and the
 *  refusal of the server. */
import { useCallback, useMemo, useState } from 'react'
import { useIntl } from 'react-intl'
import { AlertTriangle } from 'lucide-react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { Tabs } from '@/components/ui/Tabs'
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { formatDate, formatDateTime } from '@/i18n/format'
import { usePdfDownload } from '@/hooks/usePdfDownload'
import { useTimesheetActions, useTimesheetHistory, useTimesheetSheet } from '@/hooks/useTimesheet'
import { useToast } from '@/hooks/useToast'
import type { RendererState } from '@/utils/classifyError'
import { parseFilename } from '@/lib/parseFilename'
import { timesheetsApi, type TimesheetCell, type TimesheetHistoryLine, type TimesheetRow } from '@/api/timesheets'
import { HrIntlProvider, MONTH_NAMES, TIME_KIND_LABELS, WEEKDAY_LETTERS } from './hrMessages'
import { HrPrintMenu } from './HrPrintMenu'
import type { PrintFormat, PrintLang } from './hrPrint'
import { useHrQueryKeys } from './hrQueryKeys'

/** The refusal codes of the month routes (`Letflow.Modules.Hr.Timesheets`); each names its own rule. */
const REFUSALS = [
  'timesheet_month_closed',
  'reason_required',
  'reason_too_long',
  'day_outside_employment',
  'hours_invalid',
  'timesheet_conflict',
  'time_code_missing',
  'calendar_missing',
  'month_not_ended',
  'month_not_closed',
  'field_invalid',
]

/** The message of the refusal the server named; the reason of a refusal is in `detail` or in `reason`. */
export function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: Record<string, unknown> } | null | undefined
  if (e?.status === 403) return 'hr.timesheet.refusal.forbidden'
  if (e?.status === 404) return 'hr.timesheet.refusal.not_found'
  const d = e?.details ?? {}
  const code = typeof d.reason === 'string' ? d.reason : typeof d.detail === 'string' ? d.detail : ''
  return REFUSALS.includes(code) ? `hr.timesheet.refusal.${code}` : 'hr.timesheet.refusal.failed'
}

/** What the cell shows: the code of the kind, the hours when the code is the word "hours", the extra
 *  hours of the overtime and of the work on a day off. */
export function cellLabel(cell: TimesheetCell): string {
  const base = cell.code === 'hours' ? (cell.hours ?? '') : (cell.code ?? '')
  const extra = cell.extra.map((e) => `+${e.hours}`).join(' ')
  return [base, extra].filter(Boolean).join(' ')
}

/** The month the screen opens: the one before today, because a month is closed after its last day
 *  (design D8) and the month that just ended is the one the officer works on. The picker changes it. */
export function previousMonth(): { year: number; month: number } {
  const now = new Date()
  const month = now.getMonth()
  return month === 0 ? { year: now.getFullYear() - 1, month: 12 } : { year: now.getFullYear(), month }
}

/** The name of a line of the history, by the event the server wrote. */
const HISTORY_EVENT: Record<string, string> = {
  close: 'hr.timesheet.history.close',
  reopen: 'hr.timesheet.history.reopen',
  correction: 'hr.timesheet.history.correction',
  correction_removed: 'hr.timesheet.history.correctionRemoved',
}

function TimesheetInner() {
  const intl = useIntl()
  const t = useCallback(
    (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values),
    [intl],
  )
  const locale = useUiLocale()
  const toast = useToast()
  const pdf = usePdfDownload(parseFilename)
  const [year, setYear] = useState(() => previousMonth().year)
  const [month, setMonth] = useState(() => previousMonth().month)
  const [tab, setTab] = useState('sheet')
  const [open, setOpen] = useState<{ row: TimesheetRow; cell: TimesheetCell } | null>(null)
  const [kind, setKind] = useState('')
  const [hours, setHours] = useState('')
  const [reason, setReason] = useState('')
  const [closing, setClosing] = useState(false)
  const [reopening, setReopening] = useState(false)
  const [reopenReason, setReopenReason] = useState('')
  const [kindError, setKindError] = useState<string | null>(null)
  const [reasonError, setReasonError] = useState<string | null>(null)
  const [reopenError, setReopenError] = useState<string | null>(null)

  const hrKeys = useHrQueryKeys()
  const sheet = useTimesheetSheet(hrKeys, year, month)
  const history = useTimesheetHistory(hrKeys, year, month, tab === 'history')
  const { correct, uncorrect, close, reopen } = useTimesheetActions(hrKeys, year, month)

  const data = sheet.data
  const closed = data?.state === 'closed'
  const takesHours = (data?.hour_kinds ?? []).includes(kind)
  const resetCorrect = correct.reset
  const resetUncorrect = uncorrect.reset

  const openCell = useCallback((row: TimesheetRow, cell: TimesheetCell) => {
    // A refusal belongs to the cell it was given for.
    resetCorrect()
    resetUncorrect()
    setOpen({ row, cell })
    setKind(cell.kind ?? '')
    setHours(cell.hours ?? '')
    setReason('')
    setKindError(null)
    setReasonError(null)
  }, [resetCorrect, resetUncorrect])

  const dayCount = new Date(year, month, 0).getDate()
  const monthOptions = useMemo(
    () =>
      Array.from({ length: 12 }, (_, i) => ({
        value: String(i + 1),
        label: (MONTH_NAMES[locale as UiLocale] ?? MONTH_NAMES.en)[i],
      })),
    [locale],
  )
  const yearOptions = useMemo(() => {
    const thisYear = new Date().getFullYear()
    return Array.from({ length: 6 }, (_, i) => {
      const y = thisYear - 5 + i
      return { value: String(y), label: String(y) }
    })
  }, [])
  const kindOptions = useMemo(
    () =>
      Object.entries(TIME_KIND_LABELS).map(([value, names]) => ({
        value,
        label: names[locale as UiLocale] ?? names.en,
      })),
    [locale],
  )

  /** The name of a kind of time in the language of the screen (an unknown kind is shown as it is). */
  const kindName = useCallback(
    (kind: string): string => TIME_KIND_LABELS[kind]?.[locale as UiLocale] ?? kind,
    [locale],
  )

  /** The columns of the grid: the name, one column per day, the totals of the row. */
  const columns = useMemo(() => {
    /** The number of a row in the sheet (the rows are ordered by full name). */
    const rowNumber = (row: TimesheetRow): number =>
      (data?.rows ?? []).findIndex((r) => r.card_id === row.card_id)

    const days = Array.from({ length: dayCount }, (_, i) => {
      const day = i + 1
      const weekday =
        (WEEKDAY_LETTERS[locale as UiLocale] ?? WEEKDAY_LETTERS.en)[
          new Date(Date.UTC(year, month - 1, day)).getUTCDay()
        ]
      return {
        key: `d${day}`,
        label: `${day} ${weekday}`,
        render: (row: TimesheetRow) => {
          const cell = row.cells[day - 1]
          if (!cell) return null
          // The n-th computed working day of the employee, for the browser scenario: which date that is
          // depends on the month, and which row on the other employees of the company.
          const isWorkday = (c: TimesheetCell) => c.kind === 'worked_day' && c.source === 'calendar'
          const workday = isWorkday(cell) ? row.cells.slice(0, day).filter(isWorkday).length : null
          return (
            <Button
              variant="ghost"
              size="sm"
              onClick={() => openCell(row, cell)}
              data-testid={`hr-timesheet-cell-${rowNumber(row)}-${day}`}
              title={cell.conflict ? t('hr.timesheet.cell.conflictTitle') : undefined}
            >
              {cell.conflict && <AlertTriangle size={12} aria-hidden="true" />}
              {/* The glyph is decorative: the word names the conflict for a screen reader and for
                  a person who cannot see the glyph (design system rule 5). */}
              {cell.conflict && <span className="sr-only">{t('hr.timesheet.cell.conflict')}</span>}
              {workday === null ? (
                cellLabel(cell)
              ) : (
                <span data-testid={`hr-timesheet-workday-${row.card_id}-${workday}`}>{cellLabel(cell)}</span>
              )}
            </Button>
          )
        },
      }
    })
    return [
      { key: 'name', label: t('hr.timesheet.column.name'), render: (row: TimesheetRow) => row.full_name },
      ...days,
      {
        key: 'days',
        label: t('hr.timesheet.column.days'),
        align: 'end' as const,
        mono: true,
        render: (row: TimesheetRow) => row.totals.days,
      },
      {
        key: 'hours',
        label: t('hr.timesheet.column.hours'),
        align: 'end' as const,
        mono: true,
        render: (row: TimesheetRow) => row.totals.hours,
      },
      ...(data?.legend ?? [])
        .filter((l) => l.kind !== 'worked_day' && l.kind !== 'shortened_day')
        .map((l) => ({
          key: `count-${l.kind}`,
          label: l.code,
          align: 'end' as const,
          mono: true,
          render: (row: TimesheetRow) => row.totals.counts[l.kind] ?? 0,
        })),
    ]
  }, [data, dayCount, locale, month, openCell, t, year])

  function saveCorrection(): void {
    if (!open) return
    // The reason is required (design 4.1): the screen says it under the field, it does not send a
    // request the server would refuse.
    if (kind === '') {
      setKindError(t('hr.timesheet.refusal.field_invalid'))
      return
    }

    if (reason.trim() === '') {
      setReasonError(t('hr.timesheet.refusal.reason_required'))
      return
    }

    setKindError(null)
    setReasonError(null)
    uncorrect.reset()
    correct.mutate(
      {
        card_id: open.row.card_id,
        date: open.cell.date,
        kind,
        hours: !takesHours || hours === '' ? null : hours,
        reason: reason.trim(),
      },
      { onSuccess: () => { setOpen(null); toast.success(t('hr.timesheet.cell.saved')) } },
    )
  }

  function removeCorrection(): void {
    if (!open?.cell.correction_id) return
    correct.reset()
    uncorrect.mutate(open.cell.correction_id, {
      onSuccess: () => { setOpen(null); toast.success(t('hr.timesheet.cell.uncorrected')) },
    })
  }

  /** The filled sheet of the month, or the empty form of it, as PDF or Word. */
  function printSheet(group: string, format: PrintFormat, lang: PrintLang): void {
    const call = group === 'empty' ? timesheetsApi.printEmpty : timesheetsApi.print
    void pdf.run(
      `${group}-${format}-${lang}`,
      () => call(year, month, format, lang),
      `hr_timesheet-${year}-${month}.${format}`,
      () => 'hr.timesheet.print.failed',
    )
  }

  const status = (sheet.error as { status?: number } | null | undefined)?.status
  const state: RendererState = sheet.isLoading
    ? 'loading'
    : sheet.isError && (status === 401 || status === 403)
      ? 'permission-denied'
      : 'success'

  const warnings = data?.warnings
  const conflicts = warnings?.conflicts.length ?? 0
  /** What refuses the close of the month: shown over the sheet and again in the confirmation. */
  const warningBanners = (
    <>
      {conflicts > 0 && <Banner tone="warning">{t('hr.timesheet.warnings.conflicts', { count: conflicts })}</Banner>}
      {(warnings?.kinds_without_code.length ?? 0) > 0 && (
        <Banner tone="warning">
          {t('hr.timesheet.warnings.codes', { kinds: (warnings?.kinds_without_code ?? []).map(kindName).join(', ') })}
        </Banner>
      )}
      {warnings?.calendar_missing && (
        <Banner tone="warning">{t('hr.timesheet.warnings.calendar', { country: data?.country ?? '' })}</Banner>
      )}
    </>
  )

  /** The value of one side of a correction; no value means the cell as the system computes it. */
  function historyValue(value: TimesheetHistoryLine['new']): string {
    if (!value?.kind) return t('hr.timesheet.history.computed')
    const hoursText = value.hours ? `, ${t('hr.timesheet.history.hours', { hours: value.hours })}` : ''
    return `${kindName(value.kind)}${hoursText}`
  }

  function historyChange(line: TimesheetHistoryLine): string {
    if (line.event !== 'correction' && line.event !== 'correction_removed') return ''
    const name = data?.rows.find((r) => r.card_id === line.card_id)?.full_name ?? '—'
    const day = line.date ? formatDate(line.date, undefined, locale) : '—'
    return ` ${name}, ${day}: ${historyValue(line.old)} → ${historyValue(line.new)}.`
  }

  return (
    <>
      <PageHeader
        eyebrow={t('hr.timesheet.eyebrow')}
        title={t('hr.timesheet.title')}
        lede={t('hr.timesheet.lede')}
        actions={
          <>
            {data && (
              <HrPrintMenu
                label={t('hr.timesheet.print')}
                testId="hr-timesheet-print"
                groups={[
                  { id: 'filled', title: t('hr.timesheet.print.filled') },
                  { id: 'empty', title: t('hr.timesheet.print.empty') },
                ]}
                busy={pdf.busyKey !== null}
                onPick={printSheet}
              />
            )}
            {/* The actions of the month are only offered when the month is known: a month that
                could not be read cannot be closed (owner checklist 13: no dead button). */}
            {data &&
              (closed ? (
                <Button variant="primary" onClick={() => setReopening(true)} data-testid="hr-timesheet-reopen">
                  {t('hr.timesheet.reopen')}
                </Button>
              ) : (
                <Button variant="primary" onClick={() => setClosing(true)} data-testid="hr-timesheet-close">
                  {t('hr.timesheet.close')}
                </Button>
              ))}
          </>
        }
      />
      <QueryStateBoundary state={state} onRetry={() => void sheet.refetch()}>
        {pdf.error !== null && (
          <div data-testid="hr-timesheet-print-error">
            <Banner tone="danger">{t(pdf.error)}</Banner>
          </div>
        )}
        <div className="lf-toolbar">
          <Select
            name="hr-timesheet-year"
            label={t('hr.timesheet.year')}
            value={String(year)}
            options={yearOptions}
            onChange={(v) => setYear(Number(v))}
            width="s"
          />
          <Select
            name="hr-timesheet-month"
            label={t('hr.timesheet.month')}
            value={String(month)}
            options={monthOptions}
            onChange={(v) => setMonth(Number(v))}
            width="m"
          />
        </div>

        {sheet.isError && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void sheet.refetch()}>
                {t('hr.timesheet.retry')}
              </Button>
            }
          >
            {t('hr.timesheet.loadError')}
          </Banner>
        )}

        {closed && <Banner tone="info">{t('hr.timesheet.closed')}</Banner>}
        {warningBanners}

        {!sheet.isError && data && (
          <>
            <p className="lf-hint" data-testid="hr-timesheet-norm">
              {t('hr.timesheet.norm', { days: data.norm.working_days, hours: data.norm.hours })}
            </p>
            <Tabs
              idPrefix="hr-timesheet"
              aria-label={t('hr.timesheet.title')}
              items={[
                { id: 'sheet', label: t('hr.timesheet.tab.sheet') },
                { id: 'history', label: t('hr.timesheet.tab.history') },
              ]}
              selected={tab}
              onChange={setTab}
            />
            {tab === 'sheet' ? (
              <>
                <DataTable
                  data={data.rows}
                  getRowId={(row) => row.card_id}
                  emptyMessage={t('hr.timesheet.empty.title')}
                  emptyText={t('hr.timesheet.empty.text')}
                  // An empty month keeps the name column only: the message is not centred over 31 days.
                  columns={data.rows.length > 0 ? columns : columns.slice(0, 1)}
                  density="compact"
                />
                {data.legend.length > 0 && (
                  <p className="lf-hint" data-testid="hr-timesheet-legend">
                    {t('hr.timesheet.legend')}: {data.legend
                      .map((l) => `${l.code === 'hours' ? t('hr.timesheet.legend.hours') : l.code} — ${l.legend ?? kindName(l.kind)}`)
                      .join('; ')}
                  </p>
                )}
              </>
            ) : (
              <div data-testid="hr-timesheet-history">
                {history.isError && <Banner tone="danger">{t('hr.timesheet.refusal.failed')}</Banner>}
                {history.data && history.data.items.length === 0 && (
                  <p className="lf-hint">{t('hr.timesheet.history.empty')}</p>
                )}
                {history.data?.items.map((line, i) => (
                  <p key={`${line.at}-${i}`} className="lf-hint" data-testid="hr-timesheet-history-line">
                    {t(HISTORY_EVENT[line.event] ?? 'hr.timesheet.history.close')}
                    {historyChange(line)}
                    {' — '}
                    {t('hr.timesheet.history.line', {
                      at: formatDateTime(line.at, undefined, locale),
                      actor: line.actor_display_name ?? '—',
                    })}
                    {line.reason ? ` — ${line.reason}` : ''}
                  </p>
                ))}
              </div>
            )}
          </>
        )}
      </QueryStateBoundary>

      <Dialog
        open={open !== null}
        title={t('hr.timesheet.cell.title', { date: formatDate(open?.cell.date, undefined, locale) })}
        subtitle={open?.row.full_name}
        confirmText={t('hr.timesheet.cell.save')}
        onConfirm={saveCorrection}
        onCancel={() => setOpen(null)}
        isLoading={correct.isPending}
        error={
          correct.isError
            ? t(refusalId(correct.error))
            : uncorrect.isError
              ? t(refusalId(uncorrect.error))
              : null
        }
        testId="hr-timesheet-cell-dialog"
      >
        <div className="lf-form">
          <p className="lf-hint">{t(open?.cell.correction_id ? 'hr.timesheet.cell.corrected' : 'hr.timesheet.cell.computed')}</p>
          <Select
            name="hr-timesheet-kind"
            label={t('hr.timesheet.cell.kind')}
            value={kind}
            options={kindOptions}
            error={kindError ?? undefined}
            onChange={(v) => {
              setKind(v)
              setKindError(null)
              // The hours of the old kind are not the hours of a kind that takes none.
              if (!(data?.hour_kinds ?? []).includes(v)) setHours('')
            }}
            width="m"
          />
          {takesHours && (
            <Field label={t('hr.timesheet.cell.hours')} hint={t('hr.timesheet.cell.hint.hours')} width="s">
              <input
                id="hr-timesheet-hours"
                name="hours"
                value={hours}
                inputMode="decimal"
                onChange={(e) => setHours(e.target.value)}
              />
            </Field>
          )}
          <Field
            label={t('hr.timesheet.reason')}
            hint={t('hr.timesheet.hint.reason')}
            error={reasonError ?? undefined}
            width="m"
          >
            <input
              id="hr-timesheet-reason"
              name="reason"
              value={reason}
              maxLength={500}
              onChange={(e) => {
                setReason(e.target.value)
                setReasonError(null)
              }}
            />
          </Field>
          {open?.cell.correction_id && (
            <Button
              variant="secondary"
              size="sm"
              onClick={removeCorrection}
              disabled={uncorrect.isPending}
              data-testid="hr-timesheet-uncorrect"
            >
              {t('hr.timesheet.cell.uncorrect')}
            </Button>
          )}
        </div>
      </Dialog>

      <Dialog
        open={closing}
        title={t('hr.timesheet.close')}
        confirmText={t('hr.timesheet.close')}
        onConfirm={() =>
          close.mutate(undefined, {
            onSuccess: () => { setClosing(false); toast.success(t('hr.timesheet.close.done')) },
          })
        }
        onCancel={() => {
          close.reset()
          setClosing(false)
        }}
        isLoading={close.isPending}
        error={close.isError ? t(refusalId(close.error)) : null}
        testId="hr-timesheet-close-dialog"
      >
        <p>{t('hr.timesheet.close.confirm')}</p>
        {warningBanners}
      </Dialog>

      <Dialog
        open={reopening}
        title={t('hr.timesheet.reopen')}
        confirmText={t('hr.timesheet.reopen')}
        onConfirm={() => {
          if (reopenReason.trim() === '') {
            setReopenError(t('hr.timesheet.refusal.reason_required'))
            return
          }

          setReopenError(null)
          reopen.mutate(reopenReason.trim(), {
            onSuccess: () => {
              setReopening(false)
              setReopenReason('')
              toast.success(t('hr.timesheet.reopen.done'))
            },
          })
        }}
        onCancel={() => {
          reopen.reset()
          setReopenError(null)
          setReopening(false)
        }}
        isLoading={reopen.isPending}
        error={reopen.isError ? t(refusalId(reopen.error)) : null}
        testId="hr-timesheet-reopen-dialog"
      >
        <div className="lf-form">
          <Field
            label={t('hr.timesheet.reason')}
            hint={t('hr.timesheet.hint.reason')}
            error={reopenError ?? undefined}
            width="m"
          >
            <input
              id="hr-timesheet-reopen-reason"
              name="reason"
              value={reopenReason}
              maxLength={500}
              onChange={(e) => {
                setReopenReason(e.target.value)
                setReopenError(null)
              }}
            />
          </Field>
        </div>
      </Dialog>
    </>
  )
}

export default function TimesheetPage() {
  return (
    <HrIntlProvider>
      <TimesheetInner />
    </HrIntlProvider>
  )
}
