/** MaintenanceClassesPage — BP-MAINTENANCE-24 (M-6, REQ-914): the equipment classes and the work types of one
 *  class, with the form of a new class and the form of a change of a class.
 *
 *  The list and the record are the panes of ONE screen (the rule 2a of the design system): the address
 *  `admin/maintenance/classes/:id` opens the record in the pane of the list, and the address
 *  `admin/maintenance/classes/new` opens the form of a new class in the same pane. The server stays the
 *  authority: the form sends what the route accepts and shows a refusal in words. */
import { Fragment, useEffect, useState } from 'react'
import { useInfiniteQuery, useQuery, useQueryClient } from '@tanstack/react-query'
import { Plus, X } from 'lucide-react'
import { useIntl } from 'react-intl'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { useToast } from '@/hooks/useToast'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { FormSection } from '@/components/ui/FormSection'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { Skeleton } from '@/components/ui/Skeleton'
import { StatusPill, type StatusGlyph, type StatusTone } from '@/components/ui/StatusPill'
import { classifyError } from '@/utils/classifyError'
import MaintenanceClassForm from './MaintenanceClassForm'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import { maintenanceApi, type MaintenanceClass, type WorkType } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_PLAN_MANAGE, MAINTENANCE_READ } from './maintenancePermissions'

const LIST_SCREEN = 'maintenance.classes'

/** The filter of the list: every class, the active ones or the inactive ones (the server filters). */
const FILTERS = [
  { value: '', label: 'maintenance.classes.filter.all' },
  { value: 'true', label: 'maintenance.classes.filter.active' },
  { value: 'false', label: 'maintenance.classes.filter.inactive' },
] as const

/** The plan status the server sends; a value the screen does not know is shown as unknown, never as a code. */
const PLAN_STATUSES = ['active', 'paused', 'ended'] as const

/** The look of a status of this screen: a word and a glyph shape, never colour alone (rule 5). The maps of a
 *  domain live next to the module that owns the status (NOTES.md section 2). */
const CLASS_LOOK: Record<'on' | 'off', { tone: StatusTone; glyph: StatusGlyph }> = {
  on: { tone: 'success', glyph: 'dot' },
  off: { tone: 'neutral', glyph: 'dash' },
}

const PLAN_LOOK: Record<string, { tone: StatusTone; glyph: StatusGlyph }> = {
  active: { tone: 'success', glyph: 'dot' },
  paused: { tone: 'warning', glyph: 'half' },
  ended: { tone: 'neutral', glyph: 'dash' },
}

function planStatusId(status: string): string {
  return (PLAN_STATUSES as readonly string[]).includes(status)
    ? `maintenance.classes.planStatus.${status}`
    : 'maintenance.classes.planStatus.unknown'
}

/** The look of the plan status; a status the screen does not know is neutral, never a colour of its own. */
function planLook(status: string): { tone: StatusTone; glyph: StatusGlyph } {
  return PLAN_LOOK[status] ?? { tone: 'neutral', glyph: 'ring' }
}

export default function MaintenanceClassesPage({ newClass = false }: { newClass?: boolean } = {}) {
  return (
    <MaintenanceIntlProvider>
      <MaintenanceClassesScreen newClass={newClass} />
    </MaintenanceIntlProvider>
  )
}

function MaintenanceClassesScreen({ newClass }: { newClass: boolean }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { can } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const navigate = useNavigate()
  const params = useParams<{ id?: string }>()
  const [search, setSearch] = useSearchParams()
  const queryClient = useQueryClient()
  const toast = useToast()
  const [picked, setPicked] = useState<string | null>(params.id ?? null)
  // The form of a new class is the pane of this list (the rule 2a): the address names it, the list stays.
  const creating = newClass
  // The change of the record that is open: the pane of the record turns into the form of a change.
  const [editing, setEditing] = useState(false)
  useEffect(() => {
    if (params.id != null) setPicked(params.id)
  }, [params.id])
  const selectedId = params.id ?? picked
  const active = search.get('active') ?? ''
  const canRead = can(MAINTENANCE_READ)
  const canManage = can(MAINTENANCE_PLAN_MANAGE)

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
    enabled: canRead && selectedId != null && !creating,
    retry: false,
  })

  const open = (id: string) => {
    setPicked(id)
    setEditing(false)
    navigate({ pathname: `/admin/maintenance/classes/${id}`, search: search.toString() })
  }
  const close = () => {
    setPicked(null)
    setEditing(false)
    navigate({ pathname: '/admin/maintenance/classes', search: search.toString() })
  }
  /** The form of a new class opens in the pane of this list: the address names it, the list stays. */
  const startNew = () => {
    setPicked(null)
    setEditing(false)
    navigate({ pathname: '/admin/maintenance/classes/new', search: search.toString() })
  }
  const setFilter = (value: string) => {
    const next = new URLSearchParams(search)
    if (value === '') next.delete('active')
    else next.set('active', value)
    setSearch(next, { replace: true })
  }

  /** The class is saved: the list and the record are read again and the user is told. */
  const saved = async (id: string) => {
    await queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.classes(tenantId, active) })
    await queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.class(tenantId, id) })
    toast.success(t('maintenance.classes.form.saved'))
    setEditing(false)
    if (creating) {
      setPicked(id)
      navigate({ pathname: `/admin/maintenance/classes/${id}`, search: search.toString() })
    }
  }

  const columns: DataTableColumn<MaintenanceClass>[] = [
    { key: 'code', label: t('maintenance.classes.code'), mono: true, render: (r) => r.code },
    { key: 'name', label: t('maintenance.classes.name'), render: (r) => r.name },
    {
      key: 'active',
      label: t('maintenance.classes.state'),
      render: (r) => (
        <StatusPill
          tone={r.active ? CLASS_LOOK.on.tone : CLASS_LOOK.off.tone}
          glyph={r.active ? CLASS_LOOK.on.glyph : CLASS_LOOK.off.glyph}
          data-testid={`class-row-active-${r.id}`}
        >
          {t(r.active ? 'maintenance.classes.active' : 'maintenance.classes.inactive')}
        </StatusPill>
      ),
    },
    {
      key: 'plan',
      label: t('maintenance.classes.planStatus'),
      render: (r) => (
        <StatusPill
          tone={planLook(r.plan_status).tone}
          glyph={planLook(r.plan_status).glyph}
          data-testid={`class-row-plan-${r.id}`}
        >
          {t(planStatusId(r.plan_status))}
        </StatusPill>
      ),
    },
    {
      key: 'works',
      label: t('maintenance.classes.workTypes'),
      render: (r) => <span data-testid={`class-row-works-${r.id}`}>{r.work_types.length}</span>,
    },
  ]

  // The pane of the record has three states of its own: the read of the class is in flight (a skeleton), it
  // failed (a banner with a retry), and the empty pane belongs to the screen where no class is selected.
  // The form of a new class and the form of a change take the pane over while they are open.
  const detail = creating ? (
    <MaintenanceClassForm mode="create" onCancel={close} onSaved={(id) => void saved(id)} />
  ) : editing && record.data ? (
    <MaintenanceClassForm
      mode="edit"
      klass={record.data}
      onCancel={() => setEditing(false)}
      onSaved={(id) => void saved(id)}
    />
  ) : selectedId == null ? null : record.isPending ? (
    <ClassDetailSkeleton />
  ) : record.isError ? (
    <ClassDetailError onRetry={() => void record.refetch()} />
  ) : record.data ? (
    <ClassDetail
      klass={record.data}
      canManage={canManage}
      onEdit={() => setEditing(true)}
      onClose={close}
    />
  ) : null

  return (
    <>
      <PageHeader
        eyebrow={t('maintenance.common.eyebrow')}
        title={t('maintenance.classes.title')}
        lede={t('maintenance.classes.lede')}
        actions={
          canManage ? (
            <Button
              variant="primary"
              size="md"
              icon={<Plus className="lf-icon" aria-hidden="true" />}
              onClick={startNew}
              data-testid="class-create"
            >
              {t('maintenance.classes.form.new')}
            </Button>
          ) : undefined
        }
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
          // A form owns the pane: the Escape key must not drop what the user wrote.
          escapeCloses={!creating && !editing}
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
function ClassDetail({
  klass,
  canManage,
  onEdit,
  onClose,
}: {
  klass: MaintenanceClass
  /** The user may plan the maintenance: the pane offers the change of the record. */
  canManage: boolean
  onEdit: () => void
  onClose: () => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)

  return (
    <div data-testid="maintenance-class-detail">
      <DetailHeader
        title={klass.name}
        path={klass.code}
        status={
          <StatusPill
            tone={klass.active ? CLASS_LOOK.on.tone : CLASS_LOOK.off.tone}
            glyph={klass.active ? CLASS_LOOK.on.glyph : CLASS_LOOK.off.glyph}
            data-testid="class-detail-active"
          >
            {t(klass.active ? 'maintenance.classes.active' : 'maintenance.classes.inactive')}
          </StatusPill>
        }
        actions={
          <>
            {canManage && (
              <Button variant="secondary" size="sm" onClick={onEdit} data-testid="class-edit">
                {t('maintenance.classes.form.edit')}
              </Button>
            )}
            <Button
              variant="ghost"
              size="sm"
              iconOnly
              icon={<X className="lf-icon" aria-hidden="true" />}
              label={t('maintenance.common.close')}
              onClick={onClose}
              data-testid="class-close"
            />
          </>
        }
      />
      <div className="lf-card__body">
        {/* The facts of the record: the definition list of the system (a label column and the values that
            line up under it), not the rows of a form — nothing here is written. The state of the class is
            the pill of the head above; it is not repeated here. */}
        <dl className="lf-dl" data-testid="class-fields">
          <dt>{t('maintenance.classes.code')}</dt>
          <dd className="mono" data-testid="class-code">
            {klass.code}
          </dd>
          <dt>{t('maintenance.classes.name')}</dt>
          <dd data-testid="class-name">{klass.name}</dd>
          <dt>{t('maintenance.classes.planStatus')}</dt>
          <dd>
            <StatusPill
              tone={planLook(klass.plan_status).tone}
              glyph={planLook(klass.plan_status).glyph}
              data-testid="class-plan-status"
            >
              {t(planStatusId(klass.plan_status))}
            </StatusPill>
          </dd>
        </dl>
        <FormSection title={t('maintenance.classes.workTypes')}>
          <DataTable
            columns={workTypeColumns(t)}
            data={klass.work_types}
            getRowId={(w) => w.key}
            rowProps={(w) => ({ 'data-testid': `class-work-${w.key}` })}
            emptyMessage={t('maintenance.classes.noWorkTypes')}
            labels={{ loading: t('maintenance.common.loading'), retry: t('maintenance.common.retry') }}
          />
        </FormSection>
      </div>
    </div>
  )
}

/** The record pane while its read is in flight: the head and the fields of the record, so the pane keeps the
 *  shape it has when the record is open (rule 3: a loading state is a skeleton, never the empty text). The head
 *  is the shared DetailHeader of the record, with the loading word as its title. */
function ClassDetailSkeleton() {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })

  return (
    <div data-testid="class-detail-loading" role="status" aria-busy="true">
      <DetailHeader title={t('maintenance.common.loading')} />
      <div className="lf-card__body">
        <dl className="lf-dl">
          {[
            { label: 30, value: 55 },
            { label: 25, value: 75 },
            { label: 20, value: 45 },
            { label: 30, value: 60 },
          ].map((row, i) => (
            <Fragment key={i}>
              <dt>
                <Skeleton width={`${row.label}%`} />
              </dt>
              <dd>
                <Skeleton width={`${row.value}%`} />
              </dd>
            </Fragment>
          ))}
        </dl>
      </div>
    </div>
  )
}

/** The record pane when its read failed: a banner that says so and a retry (rule 3: a load error is a banner
 *  and a retry, never a silent empty pane). */
function ClassDetailError({ onRetry }: { onRetry: () => void }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })

  return (
    <div className="lf-card__body" data-testid="class-detail-error">
      <Banner
        tone="danger"
        action={
          <Button variant="secondary" size="sm" onClick={onRetry} data-testid="class-record-retry">
            {t('maintenance.common.retry')}
          </Button>
        }
      >
        {t('maintenance.classes.recordError')}
      </Banner>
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
