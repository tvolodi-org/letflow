/** MaintenanceCalendarPage — BP-MAINTENANCE-30 (M-10), the screen part. A read-only month grid of due work: the
 *  work orders by planned date (`GET /orders?planned_from&planned_until`) and the plan's next due dates that have no
 *  order yet (`GET /plans/due`). Clicking an order opens it; a due date opens the plan of its equipment. No write
 *  route is called from this screen. The server's own date is "today"; overdue has a word as well as a colour. */
import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { Button } from '@/components/ui/Button'
import { CalendarGrid, monthCells, shiftMonth } from '@/components/ui/CalendarGrid'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import { maintenanceApi, type DueView, type MaintenanceOrder } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_READ } from './maintenancePermissions'

export default function MaintenanceCalendarPage() {
  return (
    <MaintenanceIntlProvider>
      <MaintenanceCalendarScreen />
    </MaintenanceIntlProvider>
  )
}

const WEEKDAY_IDS = [0, 1, 2, 3, 4, 5, 6].map((n) => `maintenance.calendar.wd${n}`)

interface CalendarData {
  orders: MaintenanceOrder[]
  due: DueView
}

function MaintenanceCalendarScreen() {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const [month, setMonth] = useState(() => new Date().toISOString().slice(0, 7))

  const cells = monthCells(month)
  const [my, mm] = month.split('-').map(Number)
  const monthLabel = new Intl.DateTimeFormat(intl.locale, { month: 'long', year: 'numeric', timeZone: 'UTC' }).format(new Date(Date.UTC(my, mm - 1, 1)))
  const from = cells.find((c) => c.inMonth)?.iso ?? `${month}-01`
  const until = [...cells].reverse().find((c) => c.inMonth)?.iso ?? from

  const data = useQuery<CalendarData>({
    queryKey: maintenanceQueryKeys.calendar(tenantId, month),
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

  return (
    <div className="lf-calendar-page">
      <PageHeader eyebrow={t('maintenance.common.eyebrow')} title={t('maintenance.calendar.title')} lede={t('maintenance.calendar.lede')} />
      <div className="lf-calendar-bar">
        <Button variant="secondary" size="sm" onClick={() => setMonth(shiftMonth(month, -1))} data-testid="calendar-prev">
          {t('maintenance.calendar.prev')}
        </Button>
        <h2 className="lf-calendar-month mono" data-testid="calendar-month">
          {monthLabel}
        </h2>
        <Button variant="secondary" size="sm" onClick={() => setMonth(shiftMonth(month, 1))} data-testid="calendar-next">
          {t('maintenance.calendar.next')}
        </Button>
      </div>
      <QueryStateBoundary
        state={data.isError ? classifyError(data.error) : data.isLoading ? 'loading' : 'success'}
        onRetry={() => void data.refetch()}
      >
        {data.data?.due.truncated && <p data-testid="calendar-truncated">{t('maintenance.calendar.truncated')}</p>}
        {orders.length === 0 && due.length === 0 && <p data-testid="calendar-empty">{t('maintenance.calendar.empty')}</p>}
        <div className="lf-calendar-scroll">
          <CalendarGrid
            month={month}
            today={data.data?.due.today ?? null}
            label={t('maintenance.calendar.grid')}
            weekdayLabels={WEEKDAY_IDS.map(t)}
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
