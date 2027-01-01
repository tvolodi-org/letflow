/** MaintenanceOrdersPage — GH 4801 / REQ-899. The list of the work orders and the record in the detail pane
 *  (skill rule 2a). Columns: number, equipment, type, status, assignee, urgency, planned, class, created; the
 *  status, the equipment and the type are server-side filters. The primary action (New work order) sits in the
 *  page header for a holder of MaintenanceOrderManage. Assign opens a short dialog with the user picker.
 *
 *  The form of a new work order is the pane of this list as well (the rule 2a: a record is written in the pane
 *  of the list, never on a page of its own): the address `admin/maintenance/orders/new` opens it in the pane and
 *  the list stays on the screen while it is open. */
import { useEffect, useMemo, useState } from 'react'
import { useInfiniteQuery, useMutation, useQueries, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate, useParams, useSearchParams } from 'react-router-dom'
import { Plus } from 'lucide-react'
import { useAccess } from '@/auth/access'
import { useAuth } from '@/auth/AuthContext'
import { usersApi } from '@/api/identity'
import { useToast } from '@/hooks/useToast'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { Dialog } from '@/components/ui/Dialog'
import { EmptyState } from '@/components/ui/EmptyState'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { FilterBar } from '@/components/ui/FilterBar'
import { usePhoneLayout } from '@/components/ui/layout/usePhoneLayout'
import { ProcessBindingStrip } from '@/components/processBindings/ProcessBindingStrip'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { StatusPill } from '@/components/ui/StatusPill'
import { classifyError } from '@/utils/classifyError'
import { MaintenanceAssigneeSelect, useAssignees, userLabel } from './MaintenanceAssigneeSelect'
import { MaintenanceIntlProvider } from './MaintenanceIntlProvider'
import { MaintenanceOrderDetail } from './MaintenanceOrderDetail'
import MaintenanceOrderFormPage from './MaintenanceOrderFormPage'
import { maintenanceApi, ORDER_STATUSES, ORDER_TYPES, type MaintenanceOrder } from './maintenance.api'
import { maintenanceQueryKeys } from './maintenanceQueryKeys'
import { MAINTENANCE_ORDER_MANAGE, MAINTENANCE_READ } from './maintenancePermissions'
import { formatDate } from '@/i18n/format'
import { useEquipmentLoader } from './maintenancePickers'
import {
  errorMessageId,
  formatWhen,
  orderStatusMessageId,
  orderStatusTone,
  orderTypeMessageId,
  orderTypeTone,
  urgencyTone,
} from './maintenanceModel'

const LIST_SCREEN = 'maintenance.orders'

/** The screen inside the module's own IntlProvider (the labels come from the module's catalog). */
export default function MaintenanceOrdersPage({ newOrder = false }: { newOrder?: boolean } = {}) {
  return (
    <MaintenanceIntlProvider>
      <MaintenanceOrdersScreen newOrder={newOrder} />
    </MaintenanceIntlProvider>
  )
}

function MaintenanceOrdersScreen({ newOrder }: { newOrder: boolean }) {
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
  useEffect(() => {
    if (params.id != null) setPicked(params.id)
  }, [params.id])
  const selectedId = params.id ?? picked
  // The form of a new work order is the pane of this list: the address `orders/new` opens it here, and the
  // list stays on the screen while it is open.
  const creating = newOrder
  // True while the form of the pane holds an unsaved change: the Escape key belongs to the form then, not to
  // the pane (a close would drop what the user wrote).
  const [formDirty, setFormDirty] = useState(false)
  const status = search.get('status') ?? ''
  const card = search.get('card') ?? ''
  // M-6: the kind of the work (a repair after a fault or a planned repair) is a server-side filter too.
  const type = search.get('type') ?? ''
  const [assignOpen, setAssignOpen] = useState(false)
  const [assignee, setAssignee] = useState('')
  const [assigneeError, setAssigneeError] = useState<string | null>(null)

  const canRead = can(MAINTENANCE_READ)
  const canManage = can(MAINTENANCE_ORDER_MANAGE)
  const assignees = useAssignees()
  const phone = usePhoneLayout()

  const list = useInfiniteQuery({
    queryKey: maintenanceQueryKeys.orders(tenantId, status, card, type),
    queryFn: ({ pageParam }) =>
      maintenanceApi.listOrders(
        { status, assetCardId: card, type },
        pageParam === '' ? undefined : (pageParam as string),
      ),
    initialPageParam: '' as string,
    getNextPageParam: (last) => last.next_cursor ?? undefined,
    enabled: canRead,
    retry: false,
  })
  const rows: MaintenanceOrder[] = useMemo(
    () => list.data?.pages.flatMap((p) => p.rows) ?? [],
    [list.data],
  )

  // The name of a person the list of the screen does not hold: one found by a search of the picker, or one
  // that is retired (the list of the screen holds the first 200 active accounts). Such a person is read by
  // its id, so the screen names the person and not the word of an unknown one (the design of the pick: a
  // value that is no longer in the list stays visible by its name).
  const unknownPeople = useMemo(() => {
    const ids = new Set<string>()
    for (const r of rows) if (r.assignee_user_id != null && r.assignee_user_id !== '') ids.add(r.assignee_user_id)
    if (assignee !== '') ids.add(assignee)
    return [...ids].filter((id) => !assignees.users.some((u) => u.id === id))
  }, [rows, assignee, assignees.users])
  const people = useQueries({
    queries: unknownPeople.map((id) => ({
      queryKey: maintenanceQueryKeys.person(tenantId, id),
      queryFn: () => usersApi.get(id),
      retry: false,
    })),
  })
  const nameOf = (id: string | null) => {
    if (id == null) return null
    const u = assignees.users.find((x) => x.id === id) ?? people.map((q) => q.data).find((x) => x?.id === id)
    return u ? userLabel(u) : null
  }

  /** The name of a person for a text that is written ONCE (the toast of the assignment): the person is read
   *  by its id when the list of the screen does not hold them, and the text waits for the answer, so the
   *  toast names the person and not the word of an unknown one. */
  const nameOfUser = async (id: string): Promise<string | null> => {
    const known = assignees.users.find((x) => x.id === id)
    if (known) return userLabel(known)
    const u = await queryClient
      .fetchQuery({
        queryKey: maintenanceQueryKeys.person(tenantId, id),
        queryFn: () => usersApi.get(id),
        retry: false,
      })
      .catch(() => null)
    return u != null && typeof u.id === 'string' ? userLabel(u) : null
  }

  // M-6: the code of the equipment class an order was made by (the plan). The classes are read by their own
  // key: the list of the orders needs only the codes, and the class list of its own screen is a paged list.
  const classes = useQuery({
    queryKey: maintenanceQueryKeys.classCodes(tenantId),
    queryFn: () => maintenanceApi.listClasses(),
    enabled: canRead,
    retry: false,
  })
  const classCodeOf = (planId: string | null | undefined) => {
    if (planId == null || planId === '') return null
    return (classes.data?.rows ?? []).find((c) => c.id === planId)?.code ?? null
  }

  // The filter of the equipment (REQ-970): the shared search-and-choose picker. The list of the equipment is
  // not loaded by the screen, so the picker asks the server as the user types and says that the list is partial.
  const equipmentLoader = useEquipmentLoader(card, t('maintenance.orders.filterAll'))

  const order = useQuery({
    queryKey: maintenanceQueryKeys.order(tenantId, selectedId ?? ''),
    queryFn: () => maintenanceApi.getOrder(selectedId as string),
    enabled: canRead && selectedId != null && !creating,
    retry: false,
  })

  const assign = useMutation({
    mutationFn: (userId: string) => maintenanceApi.assignOrder(selectedId as string, userId),
    onSuccess: async (after, userId) => {
      setAssignOpen(false)
      setAssignee('')
      await queryClient.invalidateQueries({ queryKey: maintenanceQueryKeys.all(tenantId) })
      toast.success(
        t('maintenance.orders.assigned', {
          number: after.number ?? after.id,
          name: (await nameOfUser(userId)) ?? t('maintenance.orders.userUnknown'),
        }),
      )
    },
  })

  /** The address of the list: the filters of the list (status, card) stay, the parameter of the form (the
   *  request the work order is made from) does not — it belongs to the form, and it must not open that
   *  form again: the direct work order stays reachable from the header of the list. */
  const listSearch = () => {
    const next = new URLSearchParams(search)
    next.delete('request')
    return next.toString()
  }
  const open = (id: string) => {
    setPicked(id)
    navigate({ pathname: `/admin/maintenance/orders/${id}`, search: listSearch() })
  }
  const close = () => {
    setPicked(null)
    navigate({ pathname: '/admin/maintenance/orders', search: listSearch() })
  }
  /** The form of a new work order opens in the pane of this list: the address names it, the list stays. */
  const startNew = () => {
    setPicked(null)
    navigate({ pathname: '/admin/maintenance/orders/new', search: listSearch() })
  }
  const setFilter = (key: 'status' | 'card' | 'type', value: string) => {
    const next = new URLSearchParams(search)
    if (value === '') next.delete(key)
    else next.set(key, value)
    setSearch(next, { replace: true })
  }

  // On a phone the filters stand behind one button (platform rule 29c): it says how many are set.
  const filterCount = [status, type, card].filter((v) => v !== '').length
  const clearFilters = () => {
    const next = new URLSearchParams(search)
    for (const key of ['status', 'card', 'type']) next.delete(key)
    setSearch(next, { replace: true })
  }

  const columns: DataTableColumn<MaintenanceOrder>[] = [
    { key: 'number', label: t('maintenance.orders.number'), mono: true, render: (r) => r.number ?? t('maintenance.common.dash') },
    {
      key: 'asset',
      label: t('maintenance.orders.asset'),
      render: (r) => (
        <span data-testid={`order-row-asset-${r.id}`}>
          {r.asset.inventory_number ?? ''}
          {r.asset.name != null && r.asset.name !== '' ? ` · ${r.asset.name}` : ''}
        </span>
      ),
    },
    {
      key: 'type',
      label: t('maintenance.orders.type'),
      render: (r) => {
        const id = orderTypeMessageId(r.type)
        if (id === null) return t('maintenance.common.dash')
        return (
          <StatusPill tone={orderTypeTone(r.type)} data-testid={`order-row-type-${r.id}`}>
            {t(id)}
          </StatusPill>
        )
      },
    },
    {
      key: 'status',
      label: t('maintenance.orders.status'),
      render: (r) => (
        <StatusPill tone={orderStatusTone(r.status)} data-testid={`order-row-status-${r.id}`}>
          {t(orderStatusMessageId(r.status))}
        </StatusPill>
      ),
    },
    {
      key: 'assignee',
      label: t('maintenance.orders.assignee'),
      render: (r) =>
        r.assignee_user_id == null
          ? t('maintenance.orders.unassigned')
          : (nameOf(r.assignee_user_id) ?? t('maintenance.orders.userUnknown')),
    },
    {
      key: 'urgency',
      label: t('maintenance.orders.urgency'),
      render: (r) => <StatusPill tone={urgencyTone(r.urgency)}>{t(`maintenance.urgency.${r.urgency}`)}</StatusPill>,
    },
    {
      key: 'planned',
      label: t('maintenance.orders.planned'),
      mono: true,
      render: (r) => (
        <span data-testid={`order-row-planned-${r.id}`}>
          {formatDate(r.planned_date, undefined, intl.locale) || t('maintenance.common.dash')}
        </span>
      ),
    },
    {
      key: 'class',
      label: t('maintenance.orders.class'),
      mono: true,
      render: (r) => (
        <span data-testid={`order-row-class-${r.id}`}>{classCodeOf(r.plan_id) ?? t('maintenance.common.dash')}</span>
      ),
    },
    { key: 'created', label: t('maintenance.orders.created'), mono: true, render: (r) => formatWhen(r.created_at) },
  ]

  const newOrderButton = canManage ? (
    <Button
      variant="primary"
      size="md"
      icon={<Plus className="lf-icon" aria-hidden="true" />}
      onClick={startNew}
      data-testid="order-create"
    >
      {t('maintenance.orders.create')}
    </Button>
  ) : undefined

  const listBody = (
    <DataTable
      columns={columns}
      data={rows}
      isLoading={list.isPending}
      emptyMessage={t('maintenance.orders.empty.title')}
      emptyText={t('maintenance.orders.empty.text')}
      emptyAction={newOrderButton}
      onRowClick={(r) => open(r.id)}
      selectedId={selectedId}
      getRowId={(r) => r.id}
      error={list.isError ? t('maintenance.orders.loadError') : undefined}
      onRetry={() => void list.refetch()}
      labels={{ loading: t('maintenance.common.loading'), retry: t('maintenance.common.retry') }}
    />
  )

  const detail = creating ? (
    // The form of a new work order is the pane of the list: it reports its unsaved change, so the pane keeps
    // the Escape key while the user writes.
    <MaintenanceOrderFormPage onCancel={close} onDirtyChange={setFormDirty} />
  ) : order.data ? (
    // The key is the order that is open: the pane of the record is remounted for the next one, so the state
    // of one order never carries into the next one.
    <MaintenanceOrderDetail
      key={selectedId}
      order={order.data}
      nameOf={nameOf}
      canManage={canManage}
      onAssign={() => {
        assign.reset()
        setAssigneeError(null)
        setAssignee(order.data?.assignee_user_id ?? '')
        setAssignOpen(true)
      }}
      onClose={close}
    />
  ) : null

  return (
    <>
      <PageHeader
        eyebrow={t('maintenance.common.eyebrow')}
        title={t('maintenance.orders.title')}
        lede={t('maintenance.orders.lede')}
        primary={newOrderButton ?? null}
      />
      <ProcessBindingStrip keyPrefix="maintenance_" />
      <QueryStateBoundary state={list.isError ? classifyError(list.error) : 'success'} onRetry={() => void list.refetch()}>
        <ListDetail
          screen={LIST_SCREEN}
          listLabel={t('maintenance.orders.listPane')}
          listDefault={55}
          listMin={360}
          defaultSelectId={rows.length > 0 ? rows[0]!.id : null}
          onDefaultSelect={(id) => setPicked(id)}
          detailOpen={detail != null}
          onClose={close}
          // An unsaved form owns the Escape key: the pane stays open while the user writes, so nothing he
          // typed is dropped by a key he pressed to leave a field.
          escapeCloses={!formDirty}
          list={listBody}
          listFooter={
            list.hasNextPage ? (
              <Button variant="secondary" size="sm" onClick={() => void list.fetchNextPage()} data-testid="order-load-more">
                {t('maintenance.common.loadMore')}
              </Button>
            ) : undefined
          }
          tools={
            <FilterBar {...(phone ? { activeCount: filterCount, onClear: clearFilters } : {})}>
              <Select
                name="status"
                label={t('maintenance.orders.filter')}
                width="s"
                value={status}
                options={ORDER_STATUSES.map((s) => ({ value: s, label: t(`maintenance.orders.status.${s}`) }))}
                placeholder={t('maintenance.orders.filterAll')}
                onChange={(v) => setFilter('status', v)}
              />
              <Select
                name="type"
                label={t('maintenance.orders.typeFilter')}
                width="s"
                value={type}
                options={ORDER_TYPES.map((v) => ({ value: v, label: t(`maintenance.orders.type.${v}`) }))}
                placeholder={t('maintenance.orders.type.all')}
                onChange={(v) => setFilter('type', v)}
              />
              <RefPicker
                name="card"
                data-testid="orders-filter-equipment"
                label={t('maintenance.orders.filterCard')}
                width="m"
                value={card}
                loadOptions={equipmentLoader}
                display="codeName"
                onChange={(v) => setFilter('card', v ?? '')}
              />
            </FilterBar>
          }
          detail={detail ?? <></>}
          empty={
            <div className="lf-card__body">
              <EmptyState
                data-testid="order-pick"
                title={t('maintenance.orders.pick.title')}
                text={t('maintenance.orders.pick.text')}
              />
            </div>
          }
        />
      </QueryStateBoundary>
      <Dialog
        open={assignOpen}
        title={t('maintenance.orders.assignTitle')}
        confirmText={t('maintenance.orders.assign')}
        cancelText={t('maintenance.common.cancel')}
        isLoading={assign.isPending}
        error={assign.isError ? t(errorMessageId(assign.error)) : null}
        onCancel={() => setAssignOpen(false)}
        onConfirm={() => {
          if (assignee === '') {
            setAssigneeError(t('maintenance.orders.assignRequired'))
            return
          }
          setAssigneeError(null)
          assign.mutate(assignee)
        }}
        testId="assign-dialog"
      >
        <p>{t('maintenance.orders.assignBody')}</p>
        <MaintenanceAssigneeSelect
          value={assignee}
          onChange={setAssignee}
          error={assigneeError ?? undefined}
          // The dialog refuses an order without a person: the field is a required one.
          required
        />
      </Dialog>
    </>
  )
}
