/** MaintenanceCalendarPage — BP-MAINTENANCE-30 (M-10), the screen part. A read-only calendar of due work: the
 *  work orders by planned date (`GET /orders?planned_from&planned_until`) and the plan's next due dates that have no
 *  order yet (`GET /plans/due`). Clicking an order opens it; a due date opens the plan of its equipment. No write
 *  route is called from this screen. The server's own date is "today"; overdue has a word as well as a colour.
 *  Two views: the month (the default, as before) and the week. The view and the week live in the URL
 *  (`view=week&date=YYYY-MM-DD`), so a week can be shared as a link; the month view keeps the month it has always
 *  kept in the screen's own state. */
import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link, useSearchParams } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { Button } from '@/components/ui/Button'
import { CalendarGrid, monthCells, shiftMonth, shiftWeek, weekCells } from '@/components/ui/CalendarGrid'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import { maintenanceApi, type DueView, type MaintenanceOrder } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_READ } from './maintenancePermissions'

const WEEKDAY_IDS = [0, 1, 2, 3, 4, 5, 6].map((n) => `maintenance.calendar.wd${n}`)
const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/

interface CalendarData {
  orders: MaintenanceOrder[]
  due: DueView
}

/** The date of an ISO date, in UTC (the rule of the grid: the calendar does not move with the time zone). */
const utcDate = (iso: string): Date => {
  const [y, m, d] = iso.split('-').map(Number)
  return new Date(Date.UTC(y, m - 1, d))
}

export default function MaintenanceCalendarPage() {
  return (
    <MaintenanceIntlProvider>
      <MaintenanceCalendarScreen />
    </MaintenanceIntlProvider>
  )
}

function MaintenanceCalendarScreen() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const [search, setSearch] = useSearchParams()
  const [month, setMonth] = useState(() => new Date().toISOString().slice(0, 7))

  // The URL carries the view and the week: `view=week&date=YYYY-MM-DD`. The month view has no parameter of its own.
  const weekView = search.get('view') === 'week'
  const dateParam = search.get('date')
  const anchor = weekView && dateParam && ISO_DATE.test(dateParam) ? dateParam : `${month}-01`

  const cells = weekView ? weekCells(anchor) : monthCells(month)
  const from = cells.find((c) => c.inMonth)?.iso ?? `${month}-01`
  const until = [...cells].reverse().find((c) => c.inMonth)?.iso ?? from

  const [my, mm] = month.split('-').map(Number)
  const monthLabel = new Intl.DateTimeFormat(intl.locale, { month: 'long', year: 'numeric', timeZone: 'UTC' }).format(new Date(Date.UTC(my, mm - 1, 1)))
  const dayFormat = new Intl.DateTimeFormat(intl.locale, { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' })
  const title = weekView
    ? t('maintenance.calendar.weekOf', { date: `${dayFormat.format(utcDate(from))} – ${dayFormat.format(utcDate(until))}` })
    : monthLabel

  const data = useQuery<CalendarData>({
    queryKey: maintenanceQueryKeys.calendar(tenantId, `${from}..${until}`),
    queryFn: async () => {
      const [orders, due] = await Promise.all([maintenanceApi.plannedOrders(from, until), maintenanceApi.dueItems(from, until)])
      return { orders: orders.rows, due }
    },
    enabled: can(MAINTENANCE_READ),
    retry: false,
  })

  const orders = data.data?.orders ?? []
  const due = data.data?.due.rows ?? []
  const label = (a: { inventory_number: string | null; name: string | null }) => [a.inventory_number, a.name].filter(Boolean).join(' ')

  /** A week moves by seven days, a month by one month; the week keeps its place in the URL. */
  const step = (delta: number) => {
    if (weekView) setSearch({ view: 'week', date: shiftWeek(anchor, delta) })
    else setMonth(shiftMonth(month, delta))
  }
  const showWeek = () => setSearch({ view: 'week', date: anchor })
  const showMonth = () => {
    setMonth(anchor.slice(0, 7))
    setSearch({})
  }

  return (
    <div className="lf-calendar-page">
      <PageHeader eyebrow={t('maintenance.common.eyebrow')} title={t('maintenance.calendar.title')} lede={t('maintenance.calendar.lede')} />
      <div className="lf-calendar-bar">
        <Button variant="secondary" size="sm" onClick={() => step(-1)} data-testid="calendar-prev">
          {weekView ? t('maintenance.calendar.prevWeek') : t('maintenance.calendar.prev')}
        </Button>
        <h2 className="lf-calendar-month mono" data-testid="calendar-month">
          {title}
        </h2>
        <Button variant="secondary" size="sm" onClick={() => step(1)} data-testid="calendar-next">
          {weekView ? t('maintenance.calendar.nextWeek') : t('maintenance.calendar.next')}
        </Button>
        <div className="lf-calendar-views" role="group" aria-label={t('maintenance.calendar.view')}>
          <Button variant="secondary" size="sm" pressed={!weekView} onClick={showMonth} data-testid="calendar-view-month">
            {t('maintenance.calendar.viewMonth')}
          </Button>
          <Button variant="secondary" size="sm" pressed={weekView} onClick={showWeek} data-testid="calendar-view-week">
            {t('maintenance.calendar.viewWeek')}
          </Button>
        </div>
      </div>
      <QueryStateBoundary
        state={data.isError ? classifyError(data.error) : data.isLoading ? 'loading' : 'success'}
        onRetry={() => void data.refetch()}
      >
        {data.data?.due.truncated && <p data-testid="calendar-truncated">{t('maintenance.calendar.truncated')}</p>}
        {orders.length === 0 && due.length === 0 && <p data-testid="calendar-empty">{t('maintenance.calendar.empty')}</p>}
        <div className="lf-calendar-scroll">
          <CalendarGrid
            month={weekView ? anchor.slice(0, 7) : month}
            week={weekView ? anchor : undefined}
            today={data.data?.due.today ?? null}
            label={t('maintenance.calendar.grid')}
            weekdayLabels={WEEKDAY_IDS.map((id) => t(id))}
            renderDay={(iso) => (
              <>
                {orders
                  .filter((o) => o.planned_date === iso)
                  .map((o) => (
                    <Link key={o.id} to={`/admin/maintenance/orders/${encodeURIComponent(o.id)}`} className="lf-calendar__item" data-testid="calendar-order">
                      {o.number ?? t('maintenance.common.dash')} · {label(o.asset)}
                    </Link>
                  ))}
                {due
                  .filter((r) => r.date === iso)
                  .map((r) => (
                    <Link
                      key={`${r.asset.id}|${r.work_key}`}
                      to={`/admin/maintenance/plan/${encodeURIComponent(r.asset.id)}`}
                      className={`lf-calendar__item${r.overdue ? ' lf-calendar__item--overdue' : ''}`}
                      data-testid={r.overdue ? 'calendar-due-overdue' : 'calendar-due'}
                    >
                      {r.overdue ? `${t('maintenance.calendar.overdue')}: ` : ''}
                      {r.work_name ?? r.work_key} · {label(r.asset)}
                    </Link>
                  ))}
              </>
            )}
          />
        </div>
        <p className="lf-calendar-legend">{t('maintenance.calendar.legend')}</p>
      </QueryStateBoundary>
    </div>
  )
}
