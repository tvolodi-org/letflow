/** HrCalendarPage — the working calendar of a year (HR slice H9, build row H9-3; design
 *  `docs/bp/hr/h9-working-calendar.md` sections 3 and 5, BP-HR-91). The list pane holds the days of one
 *  year and the month grid of the same list; the panel holds one day and its facts.
 *
 *  The screen is the ONE ListDetail of the design system (the rule 2a: one record is read in the pane of the
 *  list, never on a page of its own): the list of the days and the day that is open are two panes of one
 *  screen, and the address names the day that is open (`admin/hr/calendar/day/:id`).
 *
 *  The day that is open is the one the address names, the one the reader clicks, and — on the first open —
 *  the first day of the list (the owner checklist 4: on first open the first item is selected; the employee
 *  screen opens its first card the same way, `web/src/modules/hr/HrEmployeesPage.tsx`).
 *
 *  The year is the FILTER of the list and it carries the state of that year: while the company has not
 *  opened the year, the country rows are the calendar and they are read-only (they carry no id, so there is
 *  no day to open in the panel); the officer takes the country default over with one button, and the
 *  country's rows become the company's own days. A year the country has NO default for (the pack holds no
 *  file for it) is a state of its own: the list carries no row, the screen says that the country has no
 *  default for that year, and the same button opens the company's own calendar for it empty — the officer
 *  enters the days of the year (the design, D2).
 *
 *  The permission is the existing `HrAccess`; the server refuses a caller without it (403) and answers 404
 *  for a day that is not a day of this tenant (INV-5). The calendar holds no personal data (D-277).
 *  The writes of a day (build row H9-4, BP-HR-92/93/94): a new day and a swap are written in the panel
 *  (`HrCalendarDayForm`), a day that is open is corrected there, cancelled (the row stays) or deleted (a
 *  confirm first); the country's rows have no id, so none of these is offered for them. The print of the year
 *  (BP-HR-95) sits in the header: the filled form of an own year and the empty layout. */
import { useEffect, useRef, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate, useParams, Link } from 'react-router-dom'
import { useQueryKeyTenantId } from '@/api/useTenantScopedQueryKeys'
import { formatDateTime, formatDate, localDayIso } from '@/i18n/format'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { CalendarGrid, shiftMonth } from '@/components/ui/CalendarGrid'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { DataTable } from '@/components/ui/DataTable'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { HrPrintMenu } from './HrPrintMenu'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { usePdfDownload } from '@/hooks/usePdfDownload'
import { parseFilename } from '@/lib/parseFilename'
import { useToast } from '@/hooks/useToast'
import { useUiMessages } from '@/components/ui/uiMessages'
import type { RendererState } from '@/utils/classifyError'
import { calendarRefusalId, hrCalendarApi, hrCalendarQueryKeys, type CalendarDay, type CalendarHistoryLine } from './hrCalendar.api'
import { HrCalendarDayForm } from './HrCalendarDayForm'
import { HrIntlProvider, MONTH_NAMES, WEEKDAY_LETTERS } from './hrMessages'

/** The address of the screen: the list of the days, and the day that is open in the panel. */
const CALENDAR_PATH = '/admin/hr/calendar'

/** The weekday letters of the module, Monday first: the grid of the shared component starts on Monday, the
 *  table of the module starts on Sunday (the order of `Date#getDay/0`). */
function mondayFirst(letters: string[]): string[] {
  return [...letters.slice(1), letters[0]]
}

const pad = (n: number) => String(n).padStart(2, '0')

/** The words of the actions of the change log of a day (REQ-956): the three actions a day that still
 *  exists carries. The line of a delete is not readable (the day is gone), so it has no word here. */
const HISTORY_ACTION_KEYS: Record<string, string> = {
  'hr_calendar_day.created': 'hr.calendar.history.action.created',
  'hr_calendar_day.changed': 'hr.calendar.history.action.changed',
  'hr_calendar_day.cancelled': 'hr.calendar.history.action.cancelled',
}

/** The month of a `YYYY-MM` string, as a number. */
const monthOf = (month: string): number => Number(month.slice(5))

function HrCalendarInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const ui = useUiMessages()
  const toast = useToast()
  const tenantId = useQueryKeyTenantId()
  const navigate = useNavigate()
  const { id: routeDayId } = useParams()
  const queryClient = useQueryClient()

  /** The day that is open in the panel. The address names it (`admin/hr/calendar/day/:id`) and the reader
   *  clicks it; the state below carries the day the screen opened by itself (the first day of the list, the
   *  owner checklist 4). The address wins when it names one: the day the screen opened by itself is dropped
   *  when the reader opens another day, closes the pane or asks for another year. */
  const [pickedDayId, setPickedDayId] = useState<string | null>(null)
  const openDayId = routeDayId ?? pickedDayId

  /** Until the first answer names the day of the tenant, the day of the browser stands in (never the UTC day). */
  const [today] = useState(localDayIso)
  const [year, setYear] = useState(Number(today.slice(0, 4)))
  const [yearInput, setYearInput] = useState(today.slice(0, 4))
  const [month, setMonth] = useState(monthOf(today.slice(0, 7)))
  const [confirming, setConfirming] = useState(false)
  /** The form of the panel: a new day, a swap, the correction of the open day, or none. */
  const [formMode, setFormMode] = useState<'new' | 'swap' | 'edit' | null>(null)
  /** The confirm of a cancel or a delete of the open day. */
  const [confirmDay, setConfirmDay] = useState<'cancel' | 'delete' | null>(null)
  const pdf = usePdfDownload(parseFilename)

  const calendar = useQuery({
    queryKey: hrCalendarQueryKeys.year(tenantId, year),
    queryFn: () => hrCalendarApi.year(year),
    retry: false,
  })

  /** The day of the tenant: the server's date in the tenant's own zone (the payload of the calendar
   *  carries it — the pattern of the maintenance calendar, `MaintenanceCalendarPage.tsx`). The browser's
   *  local day only opens the first request; the answer of the server moves the screen to its own year and
   *  month, and the grid marks its day as "today" (never the browser's). */
  const serverToday = calendar.data?.today ?? null
  /** The date of the server is applied once: it opens the screen on the year and the month of the company. */
  const serverDateApplied = useRef(false)
  /** The year the officer asked for wins over the year of the server. */
  const yearChosen = useRef(false)
  useEffect(() => {
    if (!serverToday || serverDateApplied.current) return
    serverDateApplied.current = true
    setMonth(Number(serverToday.slice(5, 7)))
    if (yearChosen.current) return
    const serverYear = Number(serverToday.slice(0, 4))
    setYear(serverYear)
    setYearInput(String(serverYear))
  }, [serverToday])

  /** The day that is open in the panel. It is read by its own route (`GET /working-calendar/:id`). */
  const openDay = useQuery({
    queryKey: hrCalendarQueryKeys.day(tenantId, openDayId ?? ''),
    queryFn: () => hrCalendarApi.day(openDayId as string),
    enabled: !!openDayId,
    retry: false,
  })

  /** The change log of the open day (REQ-956, build row H9-5): the lines of the tenant's own audit
   *  chain, newest first. A day of a taken-over year carries no line of its own, so the section says
   *  so instead of showing a blank panel. */
  const history = useQuery({
    queryKey: hrCalendarQueryKeys.dayHistory(tenantId, openDayId ?? ''),
    queryFn: () => hrCalendarApi.history(openDayId as string),
    enabled: !!openDayId,
    retry: false,
  })

  const takeOver = useMutation({
    mutationFn: () => hrCalendarApi.takeOver(year),
    onSuccess: () => {
      setConfirming(false)
      toast.success(t('hr.calendar.takenOver'))
      void queryClient.invalidateQueries({ queryKey: hrCalendarQueryKeys.year(tenantId, year) })
    },
  })

  const refreshCalendar = () => {
    void queryClient.invalidateQueries({ queryKey: hrCalendarQueryKeys.year(tenantId, year) })
    void queryClient.invalidateQueries({ queryKey: hrCalendarQueryKeys.days(tenantId) })
    // the change log of the open day grows with every write of it
    if (openDayId) {
      void queryClient.invalidateQueries({ queryKey: hrCalendarQueryKeys.dayHistory(tenantId, openDayId) })
    }
  }
  const [formDirty, setFormDirty] = useState(false)
  const [discarding, setDiscarding] = useState(false)
  const closeForm = () => {
    setFormMode(null)
    setFormDirty(false)
    setDiscarding(false)
  }
  const changeDay = useMutation({
    mutationFn: async (action: 'cancel' | 'delete'): Promise<void> => {
      const id = openDayId as string
      if (action === 'cancel') await hrCalendarApi.cancel(id)
      else await hrCalendarApi.remove(id)
    },
    onSuccess: (_data, action) => {
      setConfirmDay(null)
      toast.success(t(action === 'cancel' ? 'hr.calendar.cancelled' : 'hr.calendar.deleted'))
      if (action === 'delete') {
        setPickedDayId(null)
        navigate(CALENDAR_PATH)
      }
      refreshCalendar()
    },
  })

  const days: CalendarDay[] = calendar.data?.items ?? []
  /** A year the company has not opened carries the rows of the country: they are read-only. */
  const ownYear = calendar.data?.source === 'company'
  /** The country has no default for this year (the pack holds no file for it): the list is empty and
   *  the officer opens the company's own calendar for that year (the design, D2). The payload tells
   *  the two country states apart: a covered country year carries rows, a year without a default
   *  carries none. */
  const noCountryDefault = !ownYear && days.length === 0
  const status = (calendar.error as { status?: number } | null | undefined)?.status
  const notInstalled = calendar.isError && status === 404
  const forbidden = calendar.isError && (status === 401 || status === 403)
  const state: RendererState = calendar.isLoading
    ? 'loading'
    : forbidden
      ? 'permission-denied'
      : 'success'

  const parsedYear = Number(yearInput.trim())
  const yearInvalid = !Number.isInteger(parsedYear) || parsedYear < 1900 || parsedYear > 2999
  const applyYear = (): void => {
    if (yearInvalid) return
    yearChosen.current = true
    setYear(parsedYear)
    // The day that is open belongs to the year that was open: the year the officer asks for opens with no
    // day in the panel.
    setPickedDayId(null)
    if (routeDayId) navigate(CALENDAR_PATH)
  }

  const weekdays = mondayFirst(WEEKDAY_LETTERS[(intl.locale as 'en' | 'ru' | 'kk')] ?? WEEKDAY_LETTERS.en)
  const gridMonth = `${year}-${pad(month)}`
  /** The month of the grid as a NAME and a year: the heading of the grid shows a name, not the code of
   *  the month (the names are the module's own table, `MONTH_NAMES`, the shape of the timesheet). */
  const monthLabel = `${(MONTH_NAMES[(intl.locale as 'en' | 'ru' | 'kk')] ?? MONTH_NAMES.en)[month - 1]} ${year}`
  const day = openDay.data
  // The key of a new/swap form does not depend on the open day, so a click on another row keeps what was typed.
  const formKey = formMode === 'edit' ? `edit-${day?.id ?? ''}` : (formMode ?? '')
  useEffect(() => {
    setFormDirty(false)
  }, [formKey])
  /** The other half of a swap: it is a day of the same year, so the list holds it. */
  const pair = day?.pair_id ? days.find((row) => row.id === day.pair_id) : undefined
  /** The "who changed it and when" of a day: the name of the person and the moment of the change. The
   *  rows of the country default carry neither: nobody changed them, so the cell shows the dash. */
  const changedText = (row: CalendarDay): string => {
    const when = row.updated_at ? formatDateTime(row.updated_at, undefined, intl.locale) : ''
    return [row.changed_by_name, when].filter(Boolean).join(' · ') || t('hr.calendar.changed.none')
  }
  /** The first day of the company's own year: the day the panel opens on the first open (the owner checklist
   *  4). The rows of the country default carry no id, so there is no day of them to open. */
  const firstDayId = ownYear ? (days.find((row) => row.id)?.id ?? null) : null

  /** The states of the change log of the open day (REQ-956): the loading state and the refusal of the
   *  request edge come from the boundary; the load error and the empty state are the section's own. */
  const historyStatus = (history.error as { status?: number } | null | undefined)?.status
  const historyForbidden = history.isError && (historyStatus === 401 || historyStatus === 403)
  const historyFailed = !history.isLoading && !historyForbidden && history.isError
  const historyLines = history.data?.items ?? null
  const historyEmpty = historyLines !== null && historyLines.length === 0
  /** The word of one line of the log: the action of the write. */
  const historyAction = (line: CalendarHistoryLine): string => {
    const key = HISTORY_ACTION_KEYS[line.action]
    return key ? t(key) : line.action
  }
  /** What changed in one line: the date and the kind, when they differ. The chain holds no NAME of the
   *  day, so a correction of the name shows no difference at all (the open point 1 of REQ-956); the
   *  STATE of the day is carried by the action word (a cancelled day writes the action `cancelled`). */
  const historyDifference = (line: CalendarHistoryLine): string | null => {
    const before = line.before_state
    const after = line.after_state
    if (!before || !after) return null
    const parts: string[] = []
    if (before.date && after.date && before.date !== after.date) {
      parts.push(`${formatDate(before.date, undefined, intl.locale)} → ${formatDate(after.date, undefined, intl.locale)}`)
    }
    if (before.kind && after.kind && before.kind !== after.kind) {
      parts.push(`${t(`hr.calendar.kind.${before.kind}`)} → ${t(`hr.calendar.kind.${after.kind}`)}`)
    }
    return parts.length > 0 ? parts.join(' · ') : null
  }

  const printYear = (kind: 'filled' | 'empty', format: 'pdf' | 'docx', lang: 'ru' | 'kk') => {
    const read = (as: 'pdf' | 'docx') => () =>
      kind === 'filled' ? hrCalendarApi.print(year, as, lang) : hrCalendarApi.printEmpty(year, as, lang)
    void pdf.run(
      `${kind}-${format}-${lang}`,
      read(format),
      `hr_working_calendar_${year}.${format}`,
      calendarRefusalId,
      format === 'pdf' ? { fetch: read('docx'), fallbackName: `hr_working_calendar_${year}.docx` } : undefined,
    )
  }
  // The offer of a Word file belongs to the year it was asked for.
  const resetPrint = pdf.reset
  useEffect(() => resetPrint(), [year, resetPrint])
  // One Print menu: the filled calendar needs the company's own year with days; the empty form is always open.
  const canPrintFilled = ownYear && days.length > 0
  const printGroups = [
    ...(canPrintFilled ? [{ id: 'filled', title: t('hr.calendar.print.filled') }] : []),
    { id: 'empty', title: t('hr.calendar.print.empty') },
  ]

  return (
    <>
      <PageHeader
        eyebrow={t('hr.eyebrow')}
        title={t('hr.calendar.title')}
        lede={t('hr.calendar.lede')}
        actions={
          <>
            <HrPrintMenu
              label={t('hr.calendar.print')}
              testId="hr-calendar-print"
              groups={printGroups}
              busy={pdf.busyKey !== null}
              wordOnly={pdf.wordOnly}
              onPick={(group, format, lang) => printYear(group === 'empty' ? 'empty' : 'filled', format, lang)}
            />
            {ownYear && (
              <Button variant="secondary" onClick={() => setFormMode('swap')} data-testid="hr-calendar-new-swap">
                {t('hr.calendar.newSwap')}
              </Button>
            )}
            {ownYear && (
              <Button variant="primary" onClick={() => setFormMode('new')} data-testid="hr-calendar-new">
                {t('hr.calendar.new')}
              </Button>
            )}
          </>
        }
      />
      {pdf.error !== null && <Banner tone="danger">{t(pdf.error)}</Banner>}
      <QueryStateBoundary state={state} onRetry={() => void calendar.refetch()}>
        {notInstalled && <Banner tone="info">{t('hr.calendar.notInstalled')}</Banner>}
        {calendar.isError && !notInstalled && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void calendar.refetch()}>
                {ui.retry}
              </Button>
            }
          >
            {ui.loadError}
          </Banner>
        )}

        {!calendar.isError && (
          <ListDetail
            screen="hr.calendar"
            listLabel={t('hr.calendar.listPane')}
            listDefault={55}
            listMin={360}
            detailOpen={!!openDayId || formMode === 'new' || formMode === 'swap'}
            defaultSelectId={firstDayId}
            // The first day of the year opens in the pane without changing the address (the employee screen
            // does the same): the address names the day the reader opened.
            onDefaultSelect={(id) => setPickedDayId(id)}
            onClose={() => {
              setPickedDayId(null)
              navigate(CALENDAR_PATH)
            }}
            listHeader={
              <div className="lf-toolbar">
                <div>
                  <h3 className="lf-card__title">{t('hr.calendar.listTitle', { year })}</h3>
                  <p className="lf-hint" data-testid="hr-calendar-state">
                    {ownYear
                      ? t('hr.calendar.state.company')
                      : noCountryDefault
                        ? t('hr.calendar.state.noCountryDefault', { year })
                        : t('hr.calendar.state.country')}
                  </p>
                  <p className="lf-hint">
                    {t('hr.calendar.schedule', { hours: calendar.data?.schedule.hours_per_day ?? 8 })}
                  </p>
                </div>
                {!ownYear && (
                  <Button
                    variant="secondary"
                    size="sm"
                    onClick={() => setConfirming(true)}
                    data-testid="hr-calendar-take-over"
                  >
                    {noCountryDefault ? t('hr.calendar.openYear', { year }) : t('hr.calendar.takeOver')}
                  </Button>
                )}
              </div>
            }
            tools={
              <form
                className="lf-toolbar"
                onSubmit={(event) => {
                  event.preventDefault()
                  applyYear()
                }}
              >
                <Field
                  label={t('hr.calendar.year.label')}
                  width="s"
                  error={yearInvalid ? t('hr.calendar.year.invalid') : undefined}
                >
                  <input
                    name="hr-calendar-year"
                    type="number"
                    min={1900}
                    max={2999}
                    value={yearInput}
                    onChange={(event) => setYearInput(event.target.value)}
                    data-testid="hr-calendar-year"
                  />
                </Field>
                <Button type="submit" variant="secondary" size="sm" data-testid="hr-calendar-year-show">
                  {t('hr.calendar.year.show')}
                </Button>
              </form>
            }
            list={
              <>
                <DataTable
                  data={days}
                  getRowId={(row) => row.id ?? row.date}
                  rowProps={(row) => ({ 'data-testid': `hr-calendar-row-${row.date}` })}
                  selectedId={openDayId ?? null}
                  onRowClick={
                    ownYear
                      ? (row) => {
                          if (!row.id) return
                          setPickedDayId(null)
                          navigate(`${CALENDAR_PATH}/day/${encodeURIComponent(row.id)}`)
                        }
                      : undefined
                  }
                  emptyMessage={t('hr.calendar.empty.title')}
                  emptyText={
                    ownYear
                      ? t('hr.calendar.empty.text.own')
                      : t('hr.calendar.empty.text.noDefault', { year })
                  }
                  columns={[
                    { key: 'date', label: t('hr.calendar.column.date'), mono: true, render: (row) => formatDate(row.date, undefined, intl.locale) || '—' },
                    {
                      key: 'kind',
                      label: t('hr.calendar.column.kind'),
                      render: (row) => t(`hr.calendar.kind.${row.kind}`),
                    },
                    { key: 'name', label: t('hr.calendar.column.name'), render: (row) => row.name },
                    {
                      key: 'source',
                      label: t('hr.calendar.column.source'),
                      render: (row) => t(`hr.calendar.source.${row.source}`),
                    },
                    {
                      key: 'changed',
                      label: t('hr.calendar.column.changed'),
                      render: (row) => changedText(row),
                    },
                  ]}
                />
                <div className="lf-calendar-bar">
                  <Button
                    variant="secondary"
                    size="sm"
                    disabled={month <= 1}
                    onClick={() => setMonth(monthOf(shiftMonth(gridMonth, -1)))}
                    data-testid="hr-calendar-prev"
                  >
                    {t('hr.calendar.month.prev')}
                  </Button>
                  <h2 className="lf-calendar-month mono" data-testid="hr-calendar-month">
                    {monthLabel}
                  </h2>
                  <Button
                    variant="secondary"
                    size="sm"
                    disabled={month >= 12}
                    onClick={() => setMonth(monthOf(shiftMonth(gridMonth, 1)))}
                    data-testid="hr-calendar-next"
                  >
                    {t('hr.calendar.month.next')}
                  </Button>
                </div>
                <div className="lf-calendar-scroll">
                  <CalendarGrid
                    month={gridMonth}
                    today={serverToday}
                    weekdayLabels={weekdays}
                    label={t('hr.calendar.grid')}
                    renderDay={(iso) => {
                      const row = days.find((item) => item.date === iso)
                      if (!row) return null
                      // The rows of the country default carry no id: there is no day of them to open.
                      if (!row.id) return <span className="lf-calendar__item">{row.name}</span>
                      return (
                        <Link
                          to={`${CALENDAR_PATH}/day/${encodeURIComponent(row.id)}`}
                          className="lf-calendar__item"
                          data-testid={`hr-calendar-day-${iso}`}
                          onClick={() => setPickedDayId(null)}
                        >
                          {row.name}
                        </Link>
                      )
                    }}
                  />
                </div>
              </>
            }
            detail={
              formMode ? (
                <>
                  <DetailHeader
                    title={t(formMode === 'edit' ? 'hr.calendar.form.editTitle' : formMode === 'swap' ? 'hr.calendar.newSwap' : 'hr.calendar.new')}
                  />
                  <HrCalendarDayForm
                    key={formKey}
                    day={formMode === 'edit' ? (day ?? null) : null}
                    pairDate={formMode === 'edit' ? (pair?.date ?? null) : null}
                    swap={formMode === 'swap'}
                    onCancel={() => (formDirty ? setDiscarding(true) : closeForm())}
                    onDirtyChange={setFormDirty}
                    onSaved={(saved) => {
                      closeForm()
                      toast.success(t('hr.calendar.saved'))
                      refreshCalendar()
                      if (saved.id) {
                        setPickedDayId(null)
                        navigate(`${CALENDAR_PATH}/day/${encodeURIComponent(saved.id)}`)
                      }
                    }}
                  />
                </>
              ) : openDay.isLoading ? (
                <p className="lf-hint">{ui.loadingContent}</p>
              ) : openDay.isError ? (
                <Banner tone="danger">{ui.loadError}</Banner>
              ) : day ? (
                <>
                  <DetailHeader
                    title={day.name}
                    path={formatDate(day.date, undefined, intl.locale) || day.date}
                    actions={
                      day.source === 'company' ? (
                        <>
                          <Button
                            variant="secondary"
                            size="sm"
                            disabled={day.state === 'cancelled'}
                            onClick={() => setFormMode('edit')}
                            data-testid="hr-calendar-edit"
                          >
                            {t('hr.calendar.edit')}
                          </Button>
                          <Button
                            variant="secondary"
                            size="sm"
                            disabled={day.state === 'cancelled'}
                            onClick={() => setConfirmDay('cancel')}
                            data-testid="hr-calendar-cancel"
                          >
                            {t('hr.calendar.cancel')}
                          </Button>
                          <Button variant="danger" size="sm" onClick={() => setConfirmDay('delete')} data-testid="hr-calendar-delete">
                            {t('hr.calendar.delete')}
                          </Button>
                        </>
                      ) : undefined
                    }
                  />
                  {day.state === 'cancelled' && (
                    <p className="lf-hint" data-testid="hr-calendar-cancelled-hint">
                      {t('hr.calendar.cancelledHint')}
                    </p>
                  )}
                  <dl className="lf-dl" data-testid="hr-calendar-day-facts">
                    <dt>{t('hr.calendar.column.date')}</dt>
                    <dd className="mono">{formatDate(day.date, undefined, intl.locale) || '—'}</dd>
                    <dt>{t('hr.calendar.column.kind')}</dt>
                    <dd>{t(`hr.calendar.kind.${day.kind}`)}</dd>
                    <dt>{t('hr.calendar.column.name')}</dt>
                    <dd>{day.name}</dd>
                    <dt>{t('hr.calendar.column.source')}</dt>
                    <dd>{t(`hr.calendar.source.${day.source}`)}</dd>
                    <dt>{t('hr.calendar.day.changedBy')}</dt>
                    <dd>{day.changed_by_name ?? t('hr.calendar.changed.none')}</dd>
                    <dt>{t('hr.calendar.day.changedAt')}</dt>
                    <dd className="mono">
                      {day.updated_at ? formatDateTime(day.updated_at, undefined, intl.locale) : t('hr.calendar.changed.none')}
                    </dd>
                    {pair && (
                      <>
                        <dt>{t('hr.calendar.day.pair')}</dt>
                        <dd className="mono">
                          {formatDate(pair.date, undefined, intl.locale)} · {t(`hr.calendar.kind.${pair.kind}`)}
                        </dd>
                      </>
                    )}
                  </dl>
                  {/* The change log of the open day (REQ-956, build row H9-5): the lines of the tenant's
                      own audit chain, who wrote the day, when and what changed. */}
                  <section className="lf-card" aria-labelledby="hr-calendar-history-title" data-testid="hr-calendar-history">
                    <div className="lf-card__head">
                      <h3 className="lf-card__title" id="hr-calendar-history-title">
                        {t('hr.calendar.history.title')}
                      </h3>
                    </div>
                    <div className="lf-card__body">
                      <QueryStateBoundary
                        state={history.isLoading ? 'loading' : historyForbidden ? 'permission-denied' : 'success'}
                        onRetry={() => void history.refetch()}
                      >
                        {historyFailed && (
                          <Banner
                            tone="danger"
                            action={
                              <Button variant="secondary" size="sm" onClick={() => void history.refetch()}>
                                {ui.retry}
                              </Button>
                            }
                          >
                            {t('hr.calendar.history.loadError')}
                          </Banner>
                        )}
                        {historyEmpty && (
                          <p className="lf-hint" data-testid="hr-calendar-history-empty">
                            {t('hr.calendar.history.empty')}
                          </p>
                        )}
                        {historyLines && historyLines.length > 0 && (
                          <DataTable
                            data={historyLines}
                            emptyMessage={t('hr.calendar.history.empty')}
                            getRowId={(row) => `${row.action}-${row.timestamp}`}
                            columns={[
                              {
                                key: 'action',
                                label: t('hr.calendar.history.column.action'),
                                render: row => (
                                  <span>
                                    {historyAction(row)}
                                    {historyDifference(row) && (
                                      <span className="lf-hint"> · {historyDifference(row)}</span>
                                    )}
                                  </span>
                                ),
                              },
                              {
                                key: 'actor',
                                label: t('hr.calendar.history.column.actor'),
                                // a write of the system and a person who is gone have no name: the screen
                                // shows nothing, never a raw id
                                render: row => row.actor_name ?? '—',
                              },
                              {
                                key: 'when',
                                label: t('hr.calendar.history.column.when'),
                                mono: true,
                                // the minute, not the second (the way the three languages of the
                                // catalogue read it)
                                render: row => formatDateTime(row.timestamp, { second: undefined }, intl.locale),
                              },
                            ]}
                          />
                        )}
                      </QueryStateBoundary>
                    </div>
                  </section>
                </>
              ) : null
            }
          />
        )}
      </QueryStateBoundary>

      <ConfirmDialog
        open={confirming}
        title={
          noCountryDefault
            ? t('hr.calendar.openYear.title', { year })
            : t('hr.calendar.takeOver.title', { year })
        }
        body={noCountryDefault ? t('hr.calendar.openYear.body') : t('hr.calendar.takeOver.body')}
        confirmText={noCountryDefault ? t('hr.calendar.openYear.confirm') : t('hr.calendar.takeOver.confirm')}
        onConfirm={() => takeOver.mutate()}
        onCancel={() => setConfirming(false)}
        isLoading={takeOver.isPending}
        error={takeOver.isError ? t(calendarRefusalId(takeOver.error)) : null}
      />
      <ConfirmDialog
        open={discarding}
        title={t('hr.calendar.discard.title')}
        body={t('hr.calendar.discard.body')}
        confirmText={t('hr.calendar.discard.confirm')}
        onConfirm={closeForm}
        onCancel={() => setDiscarding(false)}
      />
      <ConfirmDialog
        open={confirmDay !== null}
        title={t(confirmDay === 'delete' ? 'hr.calendar.delete.title' : 'hr.calendar.cancel.title')}
        body={t(confirmDay === 'delete' ? 'hr.calendar.delete.body' : 'hr.calendar.cancel.body')}
        confirmText={t(confirmDay === 'delete' ? 'hr.calendar.delete' : 'hr.calendar.cancel')}
        confirmVariant={confirmDay === 'delete' ? 'danger' : 'primary'}
        onConfirm={() => confirmDay && changeDay.mutate(confirmDay)}
        onCancel={() => {
          setConfirmDay(null)
          changeDay.reset()
        }}
        isLoading={changeDay.isPending}
        error={changeDay.isError ? t(calendarRefusalId(changeDay.error)) : null}
      />
    </>
  )
}

export default function HrCalendarPage() {
  return (
    <HrIntlProvider>
      <HrCalendarInner />
    </HrIntlProvider>
  )
}
