/** MaintenanceClassesPage — BP-MAINTENANCE-24 (M-6, REQ-914): the equipment classes and the work types of one
 *  class. Read only: the write half (the form of a class, the link of a card) is a later slice.
 *
 *  The list and the record are the panes of ONE screen (the rule 2a of the design system): the address
 *  `admin/maintenance/classes/:id` opens the record in the pane of the list. The server stays the authority. */
import { useEffect, useState } from 'react'
import { useInfiniteQuery, useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill } from '@/components/ui/StatusPill'
import { classifyError } from '@/utils/classifyError'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import { maintenanceApi, type MaintenanceClass, type WorkType } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_READ } from './maintenancePermissions'

const LIST_SCREEN = 'maintenance.classes'

/** The filter of the list: every class, the active ones or the inactive ones (the server filters). */
const FILTERS = [
  { value: '', label: 'maintenance.classes.filter.all' },
  { value: 'true', label: 'maintenance.classes.filter.active' },
  { value: 'false', label: 'maintenance.classes.filter.inactive' },
] as const

/** The plan status the server sends; a value the screen does not know is shown as unknown, never as a code. */
const PLAN_STATUSES = ['active', 'paused', 'ended'] as const

function planStatusId(status: string): string {
  return (PLAN_STATUSES as readonly string[]).includes(status)
    ? `maintenance.classes.planStatus.${status}`
    : 'maintenance.classes.planStatus.unknown'
}

export default function MaintenanceClassesPage() {
  return (
    <MaintenanceIntlProvider>
      <MaintenanceClassesScreen />
    </MaintenanceIntlProvider>
  )
}

function MaintenanceClassesScreen() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const navigate = useNavigate()
  const params = useParams<{ id?: string }>()
  const [search, setSearch] = useSearchParams()
  const [picked, setPicked] = useState<string | null>(params.id ?? null)
  useEffect(() => {
    if (params.id != null) setPicked(params.id)
  }, [params.id])
  const selectedId = params.id ?? picked
  const active = search.get('active') ?? ''
  const canRead = can(MAINTENANCE_READ)

  const list = useInfiniteQuery({
    queryKey: maintenanceQueryKeys.classes(tenantId, active),
    queryFn: ({ pageParam }) =>
      maintenanceApi.listClasses(
        active === '' ? undefined : active === 'true',
        pageParam === '' ? undefined : (pageParam as string),
      ),
    initialPageParam: '' as string,
    getNextPageParam: (last) => last.next_cursor ?? undefined,
    enabled: canRead,
    retry: false,
  })
  const rows: MaintenanceClass[] = list.data?.pages.flatMap((p) => p.rows) ?? []

  const record = useQuery({
    queryKey: maintenanceQueryKeys.class(tenantId, selectedId ?? ''),
    queryFn: () => maintenanceApi.getClass(selectedId as string),
    enabled: canRead && selectedId != null,
    retry: false,
  })

  const open = (id: string) => {
    setPicked(id)
    navigate({ pathname: `/admin/maintenance/classes/${id}`, search: search.toString() })
  }
  const close = () => {
    setPicked(null)
    navigate({ pathname: '/admin/maintenance/classes', search: search.toString() })
  }
  const setFilter = (value: string) => {
    const next = new URLSearchParams(search)
    if (value === '') next.delete('active')
    else next.set('active', value)
    setSearch(next, { replace: true })
  }

  const columns: DataTableColumn<MaintenanceClass>[] = [
    { key: 'code', label: t('maintenance.classes.code'), mono: true, render: (r) => r.code },
    { key: 'name', label: t('maintenance.classes.name'), render: (r) => r.name },
    {
      key: 'active',
      label: t('maintenance.classes.state'),
      render: (r) => (
        <StatusPill tone={r.active ? 'success' : 'neutral'} data-testid={`class-row-active-${r.id}`}>
          {t(r.active ? 'maintenance.classes.active' : 'maintenance.classes.inactive')}
        </StatusPill>
      ),
    },
    {
      key: 'plan',
      label: t('maintenance.classes.planStatus'),
      render: (r) => (
        <span data-testid={`class-row-plan-${r.id}`}>{t(planStatusId(r.plan_status))}</span>
      ),
    },
    {
      key: 'works',
      label: t('maintenance.classes.workTypes'),
      render: (r) => <span data-testid={`class-row-works-${r.id}`}>{r.work_types.length}</span>,
    },
  ]

  const detail = record.data ? (
    <ClassDetail klass={record.data} onClose={close} />
  ) : null

  return (
    <>
      <PageHeader
        eyebrow={t('maintenance.common.eyebrow')}
        title={t('maintenance.classes.title')}
        lede={t('maintenance.classes.lede')}
      />
      <QueryStateBoundary
        state={list.isError ? classifyError(list.error) : 'success'}
        onRetry={() => void list.refetch()}
      >
        <ListDetail
          screen={LIST_SCREEN}
          listLabel={t('maintenance.classes.listPane')}
          listDefault={55}
          listMin={360}
          defaultSelectId={rows.length > 0 ? rows[0]!.id : null}
          onDefaultSelect={(id) => setPicked(id)}
          detailOpen={detail != null}
          onClose={close}
          list={
            <DataTable
              columns={columns}
              data={rows}
              isLoading={list.isPending}
              emptyMessage={t('maintenance.classes.empty')}
              onRowClick={(r) => open(r.id)}
              selectedId={selectedId}
              getRowId={(r) => r.id}
              error={list.isError ? t('maintenance.classes.loadError') : undefined}
              onRetry={() => void list.refetch()}
              labels={{ loading: t('maintenance.common.loading'), retry: t('maintenance.common.retry') }}
            />
          }
          listFooter={
            list.hasNextPage ? (
              <Button variant="secondary" size="sm" onClick={() => void list.fetchNextPage()} data-testid="class-load-more">
                {t('maintenance.common.loadMore')}
              </Button>
            ) : undefined
          }
          tools={
            <div className="lf-toolbar">
              <Select
                name="active"
                label={t('maintenance.classes.filter')}
                width="s"
                value={active}
                options={FILTERS.map((f) => ({ value: f.value, label: t(f.label) }))}
                onChange={(v) => setFilter(v)}
              />
            </div>
          }
          detail={detail ?? <></>}
          empty={
            <div className="lf-card__body">
              <EmptyState data-testid="class-pick" title={t('maintenance.classes.pick')} />
            </div>
          }
        />
      </QueryStateBoundary>
    </>
  )
}

/** The record of a class: its fields and the work types it repeats. */
function ClassDetail({ klass, onClose }: { klass: MaintenanceClass; onClose: () => void }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)

  return (
    <div data-testid="maintenance-class-detail">
      <DetailHeader
        title={klass.name}
        path={klass.code}
        status={
          <StatusPill tone={klass.active ? 'success' : 'neutral'} data-testid="class-detail-active">
            {t(klass.active ? 'maintenance.classes.active' : 'maintenance.classes.inactive')}
          </StatusPill>
        }
        actions={
          <Button
            variant="ghost"
            size="sm"
            iconOnly
            label={t('maintenance.common.close')}
            onClick={onClose}
            data-testid="class-close"
          />
        }
      />
      <div className="lf-card__body">
        <dl className="lf-form" data-testid="class-fields">
          <div className="lf-form__row">
            <dt className="lf-label">{t('maintenance.classes.code')}</dt>
            <dd className="lf-control--mono" data-testid="class-code">
              {klass.code}
            </dd>
          </div>
          <div className="lf-form__row">
            <dt className="lf-label">{t('maintenance.classes.name')}</dt>
            <dd data-testid="class-name">{klass.name}</dd>
          </div>
          <div className="lf-form__row">
            <dt className="lf-label">{t('maintenance.classes.state')}</dt>
            <dd data-testid="class-active">
              {t(klass.active ? 'maintenance.classes.active' : 'maintenance.classes.inactive')}
            </dd>
          </div>
          <div className="lf-form__row">
            <dt className="lf-label">{t('maintenance.classes.planStatus')}</dt>
            <dd data-testid="class-plan-status">{t(planStatusId(klass.plan_status))}</dd>
          </div>
        </dl>
        <section className="lf-form__section">
          <h3 className="lf-form__title">{t('maintenance.classes.workTypes')}</h3>
          <DataTable
            columns={workTypeColumns(t)}
            data={klass.work_types}
            getRowId={(w) => w.key}
            rowProps={(w) => ({ 'data-testid': `class-work-${w.key}` })}
            emptyMessage={t('maintenance.classes.noWorkTypes')}
            labels={{ loading: t('maintenance.common.loading'), retry: t('maintenance.common.retry') }}
          />
        </section>
      </div>
    </div>
  )
}

/** The period of a work type: every N days or every N months. */
function periodText(
  t: (id: string, values?: Record<string, string | number>) => string,
  w: WorkType,
): string {
  return t(w.period_unit === 'month' ? 'maintenance.classes.periodMonth' : 'maintenance.classes.periodDay', {
    count: w.period_value,
  })
}

/** The columns of the work types of a class. */
function workTypeColumns(
  t: (id: string, values?: Record<string, string | number>) => string,
): DataTableColumn<WorkType>[] {
  return [
    { key: 'key', label: t('maintenance.classes.workKey'), mono: true, render: (w) => w.key },
    { key: 'name', label: t('maintenance.classes.name'), render: (w) => w.name },
    { key: 'period', label: t('maintenance.classes.period'), render: (w) => periodText(t, w) },
    { key: 'checklist', label: t('maintenance.classes.checklist'), render: (w) => w.checklist },
  ]
}
