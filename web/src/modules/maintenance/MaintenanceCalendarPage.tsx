/** MaintenanceCalendarPage — BP-MAINTENANCE-30 (M-10), the screen part. A read-only calendar of due work: the
 *  work orders by planned date (`GET /orders?planned_from&planned_until`) and the plan's next due dates that have no
 *  order yet (`GET /plans/due`). Clicking an order opens it; a due date opens the plan of its equipment. No write
 *  route is called from this screen. The server's own date is "today"; overdue has a word as well as a colour.
 *  Two views: the month (the default, as before) and the week. The view and the week live in the URL
 *  (`view=week&date=YYYY-MM-DD`), so a week can be shared as a link; the month view keeps the month it has always
 *  kept in the screen's own state.
 *  Two filters sit under the header: the type of the order (corrective / preventive) and the class of the plan. They
 *  live in the URL as well (`type`, `class_id`), so a filtered calendar can be shared as a link; the filters stay in
 *  the address when the view or the week changes. "Plan" and "class" are ONE filter: the class of the plan that made
 *  the order (`plan_id`) and the class of the due row (`class_id`) are the same class. */
import { useEffect, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link, useSearchParams } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { Button } from '@/components/ui/Button'
import { CalendarGrid, monthCells, shiftMonth, shiftWeek, weekCells } from '@/components/ui/CalendarGrid'
import { FilterBar, type FilterChip } from '@/components/ui/FilterBar'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { classifyError } from '@/utils/classifyError'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import { maintenanceApi, type ClassPage, type DueView, type MaintenanceOrder } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_READ } from './maintenancePermissions'
import { formatPeriod, localDayIso } from '@/i18n/format'
import { classText, useClassLoader } from './maintenancePickers'

const WEEKDAY_IDS = [0, 1, 2, 3, 4, 5, 6].map((n) => `maintenance.calendar.wd${n}`)
const ISO_DATE = /^\d{4}-\d{2}-\d{2}$/
/** The types of an order the server filters by (`GET /orders?type=`). */
const ORDER_TYPES = ['corrective', 'preventive'] as const
type OrderType = (typeof ORDER_TYPES)[number]
/** The label of every type of an order. */
const ORDER_TYPE_LABELS: Record<OrderType, string> = {
  corrective: 'maintenance.calendar.typeCorrective',
  preventive: 'maintenance.calendar.typePreventive',
}

interface CalendarData {
  orders: MaintenanceOrder[]
  due: DueView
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
  // The month the reader moved to wins; else the month of the tenant day (the server's `today`); the browser's
  // own day stands in until the server has answered.
  const [pickedMonth, setMonth] = useState<string | null>(null)
  const [tenantMonth, setTenantMonth] = useState<string | null>(null)
  const [localMonth] = useState(() => localDayIso().slice(0, 7))
  const month = pickedMonth ?? tenantMonth ?? localMonth

  // The URL carries the view and the week: `view=week&date=YYYY-MM-DD`. The month view has no parameter of its own.
  const weekView = search.get('view') === 'week'
  const dateParam = search.get('date')
  const anchor = weekView && dateParam && ISO_DATE.test(dateParam) ? dateParam : `${month}-01`

  // The URL carries the two filters as well: `type` (the type of the order) and `class_id` (the class of the plan).
  const rawType = search.get('type') ?? ''
  const typeFilter: OrderType | '' = ORDER_TYPES.find((type) => type === rawType) ?? ''
  const classFilter = search.get('class_id') ?? ''
  const filtered = typeFilter !== '' || classFilter !== ''

  const cells = weekView ? weekCells(anchor) : monthCells(month)
  const from = cells.find((c) => c.inMonth)?.iso ?? `${month}-01`
  const until = [...cells].reverse().find((c) => c.inMonth)?.iso ?? from

  const [my, mm] = month.split('-').map(Number)
  const monthLabel = new Intl.DateTimeFormat(intl.locale, { month: 'long', year: 'numeric', timeZone: 'UTC' }).format(new Date(Date.UTC(my, mm - 1, 1)))
  const title = weekView
    ? t('maintenance.calendar.weekOf', { date: formatPeriod(from, until, intl.locale) })
    : monthLabel

  const data = useQuery<CalendarData>({
    queryKey: maintenanceQueryKeys.calendar(tenantId, `${from}..${until}`, typeFilter, classFilter),
    queryFn: async () => {
      const [orders, due] = await Promise.all([
        maintenanceApi.plannedOrders(from, until, {
          type: typeFilter === '' ? undefined : typeFilter,
          planId: classFilter === '' ? undefined : classFilter,
        }),
        // A due date is always preventive: with the corrective type there is no due row at all, so the server is
        // not asked for them.
        typeFilter === 'corrective'
          ? Promise.resolve<DueView>({ today: null, truncated: false, rows: [] })
          : maintenanceApi.dueItems(from, until, classFilter === '' ? undefined : classFilter),
      ])
      return { orders: orders.rows, due }
    },
    enabled: can(MAINTENANCE_READ),
    retry: false,
  })

  // The first day the server names fixes the month the screen opens on.
  const serverToday = data.data?.due.today ?? null
  useEffect(() => {
    if (serverToday) setTenantMonth((known) => known ?? serverToday.slice(0, 7))
  }, [serverToday])

  // The pick of the class filter (REQ-970): the shared search-and-choose picker. The list of the classes is not
  // loaded by the screen, so the picker asks the server as the user types, through the route of the module, and
  // says that the list it shows is partial. A class of the address that the list does not offer is read by its id
  // and stays visible by its name: the pick always shows the filter that is in force and never an empty control.
  const classLoader = useClassLoader(t('maintenance.calendar.classAll'), classFilter, t('maintenance.calendar.classUnknown'))
  // The classes of the tenant (the list of the module, M-6): the chip of the filter names the chosen class the
  // way the picker shows it. Its own cache key: the list of the classes reads the same rows with a paged shape,
  // and one entry holds one shape. The picker reads the same key, so the list is read once. A list that does not
  // come leaves the calendar working with no class filter (the screen does not fail on it).
  const classes = useQuery<ClassPage>({
    queryKey: maintenanceQueryKeys.calendarClasses(tenantId),
    queryFn: () => maintenanceApi.listClasses(true),
    enabled: can(MAINTENANCE_READ),
    retry: false,
  })
  const classRows = classes.data?.rows ?? []
  // The class of the filter in force, when the list of the screen does not hold it (retired, or past the page):
  // it is read by its id, the same read the pick of the class makes, so the chip of the filter and the field
  // name the class the same way (the design of the pick: a filter's chip shows the same text as its field).
  const classInForce = useQuery({
    queryKey: maintenanceQueryKeys.class(tenantId, classFilter),
    queryFn: () => maintenanceApi.getClass(classFilter),
    enabled: classFilter !== '' && (classes.isSuccess || classes.isError) && !classRows.some((c) => c.id === classFilter),
    retry: false,
  })
  const classById = classInForce.data
  const pickedClass =
    classRows.find((c) => c.id === classFilter) ??
    (classById != null && typeof classById.id === 'string' ? classById : undefined)

  const orders = data.data?.orders ?? []
  const due = data.data?.due.rows ?? []
  const label = (a: { inventory_number: string | null; name: string | null }) => [a.inventory_number, a.name].filter(Boolean).join(' ')

  /** The address of the screen: the filters, the view and the week. A part that is not set is not in the address. */
  const address = (next: { type?: string; classId?: string; view?: 'week'; date?: string }) => {
    const params: Record<string, string> = {}
    if (next.type) params.type = next.type
    if (next.classId) params.class_id = next.classId
    if (next.view) params.view = next.view
    if (next.date) params.date = next.date
    return params
  }
  /** The view and the week of the current address; the month view has neither. */
  const viewOf = (): { view?: 'week'; date?: string } => (weekView ? { view: 'week', date: anchor } : {})

  /** A week moves by seven days, a month by one month; the week keeps its place in the URL. */
  const step = (delta: number) => {
    if (weekView) setSearch(address({ type: typeFilter, classId: classFilter, view: 'week', date: shiftWeek(anchor, delta) }))
    else setMonth(shiftMonth(month, delta))
  }
  const showWeek = () => setSearch(address({ type: typeFilter, classId: classFilter, view: 'week', date: anchor }))
  const showMonth = () => {
    setMonth(anchor.slice(0, 7))
    setSearch(address({ type: typeFilter, classId: classFilter }))
  }
  /** One filter changes; the view and the week stay where they are. */
  const setType = (value: string) => setSearch(address({ type: value, classId: classFilter, ...viewOf() }))
  const setClass = (value: string) => setSearch(address({ type: typeFilter, classId: value, ...viewOf() }))
  const clearFilters = () => setSearch(address(viewOf()))

  const chips: FilterChip[] = []
  if (typeFilter !== '') {
    chips.push({
      id: 'type',
      label: t(ORDER_TYPE_LABELS[typeFilter]),
    })
  }
  if (classFilter !== '') {
    chips.push({ id: 'class', label: pickedClass ? classText(pickedClass) : t('maintenance.calendar.classUnknown') })
  }

  return (
    <div className="lf-calendar-page">
      <PageHeader eyebrow={t('maintenance.common.eyebrow')} title={t('maintenance.calendar.title')} lede={t('maintenance.calendar.lede')} />
      <FilterBar
        onClear={clearFilters}
        activeChips={chips}
        onRemoveChip={(id) => (id === 'type' ? setType('') : setClass(''))}
        labels={{ clear: t('maintenance.calendar.clearFilters'), remove: t('maintenance.calendar.removeFilter') }}
      >
        <Select
          name="type"
          label={t('maintenance.calendar.filterType')}
          width="s"
          data-testid="calendar-filter-type"
          value={typeFilter}
          options={[
            { value: '', label: t('maintenance.calendar.typeAll') },
            ...ORDER_TYPES.map((type) => ({ value: type, label: t(ORDER_TYPE_LABELS[type]) })),
          ]}
          onChange={setType}
        />
        <RefPicker
          name="class"
          label={t('maintenance.calendar.filterClass')}
          width="m"
          data-testid="calendar-filter-class"
          value={classFilter}
          loadOptions={classLoader}
          onChange={(v) => setClass(v ?? '')}
        />
      </FilterBar>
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
        {orders.length === 0 && due.length === 0 && (
          <p data-testid={filtered ? 'calendar-filtered-empty' : 'calendar-empty'}>
            {filtered ? t('maintenance.calendar.filteredEmpty') : t('maintenance.calendar.empty')}
          </p>
        )}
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
