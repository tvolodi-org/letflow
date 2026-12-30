/** HrNewOrderMenu — the "New order" menu of the order register (T-4750).
 *
 *  The menu is built from the REGISTRY of the server (`GET /api/v1/modules/hr/order-kinds`): the
 *  kinds the module knows and the start of each one. Before this change the menu held a fixed list
 *  of four kinds, so a user who looked at it could not find the hiring, the leave, the dismissal or
 *  the cancellation: they were reachable only from other screens.
 *
 *  Every entry opens the RIGHT start, never a dead end:
 *
 *  - `draft` (the bonus and the three kinds of the working time): the draft form of the kind opens
 *    in the register;
 *  - `hiring`: the hiring process starts and its screen opens (the hiring order is written by the
 *    process, not by hand);
 *  - `employee_tab` (the leave and the dismissal): the officer chooses the employee with the picker
 *    of the card (T-4741) and the tab of that card opens, at the form of the kind;
 *  - `cancel_order` (the cancellation): the officer chooses the order to cancel (the approved and
 *    printed orders of the register, searched by number) and the cancelling section of that order
 *    opens.
 *
 *  A kind the caller may not create is NOT in the list (the server filters it, and the web checks
 *  the permission the server names). A kind with no start in the web yet is in the list with
 *  `available: false`: it shows disabled with the reason, so it does not disappear silently.
 */
import { useMemo, useState, type ReactElement } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { useIntl, type IntlShape } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { NewMenu } from '@/components/ui/NewMenu'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { useToast } from '@/hooks/useToast'
import { hrApi, type HrOrder, type HrOrderKind } from './hr.api'
import { HrEmployeePicker } from './HrEmployeePicker'
import { useHrQueryKeys } from './hrQueryKeys'
import { HR_ACCESS } from './hrPermissions'
import { formatDate } from '@/i18n/format'

/** The states of an order that another order may cancel. The rule of the server is the rule of the
 *  picker: an approved, a printed or a closed order can be cancelled
 *  (`Letflow.Modules.Hr.Orders`, the state in `~w(approved printed closed)`), so the picker offers
 *  all three and a closed order is reachable from here too. */
const CANCELLABLE = ['approved', 'printed', 'closed']

/** The cap of the register's list (the server reads at most this many orders). The dialog of the
 *  cancellation reads the register's own list, so it shows the same rows and the same cap as the
 *  register screen (the notice of a cut list is the register's own). */
const LIST_CAP = 500

/** One entry of the menu: the kind of the registry, the type of it (a kind with one form per type)
 *  and whether the entry is disabled (a kind with no start in the web yet). */
interface MenuEntry {
  id: string
  entry: HrOrderKind
  type?: string
  disabled: boolean
}

/** What the menu waits for: the employee of the leave or dismissal order, the order to cancel. */
interface Waiting {
  start: 'employee_tab' | 'cancel_order'
  kind: string
  tab?: string
  type?: string
}

/** The label of a kind in the UI language. A kind with one form per type (the dismissal) has one
 *  entry per type, and the catalogue holds the WHOLE text of that entry (`hr.orders.entry.<kind>.<type>`),
 *  so the label the user reads is a string of the catalogue (the browser scenario names it). A kind
 *  whose entry label is not in the catalogue yet shows the kind alone, never the raw key of a
 *  message. */
function kindLabel(intl: IntlShape, kind: string, type?: string): string {
  const t = (id: string) => intl.formatMessage({ id })
  if (type === undefined) return t(`hr.orders.kind.${kind}`)
  const entry = `hr.orders.entry.${kind}.${type}`
  if (!(entry in intl.messages)) return t(`hr.orders.kind.${kind}`)
  return t(entry)
}

export function HrNewOrderMenu({ onDraft }: { onDraft: (kind: string) => void }): ReactElement | null {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useHrQueryKeys()
  const navigate = useNavigate()
  const access = useAccess()
  const toast = useToast()

  const kinds = useQuery({
    queryKey: keys.orderKinds(),
    queryFn: () => hrApi.orderKinds(),
    retry: false,
  })

  /** What the start of the chosen kind waits for. */
  const [waiting, setWaiting] = useState<Waiting | null>(null)
  /** The card the officer chose for the leave or the dismissal order. */
  const [employee, setEmployee] = useState('')
  /** The order the officer chose to cancel. */
  const [order, setOrder] = useState<string | null>(null)

  const hiring = useMutation({
    mutationFn: () => hrApi.startHiring(),
    onSuccess: (started) => {
      navigate(`/admin/hr/hirings/${encodeURIComponent(started.id)}`)
    },
    onError: () => {
      toast.error(t('hr.orders.new.hiringFailed'))
    },
  })

  const start = (entry: HrOrderKind, type?: string): void => {
    switch (entry.start) {
      case 'draft':
        onDraft(entry.kind)
        return
      case 'hiring':
        hiring.mutate()
        return
      case 'employee_tab':
        setEmployee('')
        setWaiting({ start: 'employee_tab', kind: entry.kind, tab: entry.tab, type })
        return
      case 'cancel_order':
        setOrder(null)
        setWaiting({ start: 'cancel_order', kind: entry.kind })
        return
      default:
        return
    }
  }

  /** The entries the menu offers: the kinds of the registry the caller may create. */
  const entries = useMemo<MenuEntry[]>(() => {
    const items = kinds.data?.items ?? []
    const out: MenuEntry[] = []
    for (const entry of items) {
      // A kind the caller may not create is not shown at all.
      if (entry.permission && !access.can(entry.permission)) continue
      if (!entry.available) {
        out.push({ id: entry.kind, entry, type: undefined, disabled: true })
        continue
      }
      const types = entry.types ?? []
      if (types.length === 0) {
        out.push({ id: entry.kind, entry, type: undefined, disabled: false })
        continue
      }
      for (const type of types) out.push({ id: `${entry.kind}-${type}`, entry, type, disabled: false })
    }
    return out
  }, [kinds.data, access])

  // The menu belongs to the officer who may create an order: a caller without the HR access sees
  // no menu at all (the server refuses the list of the kinds as well).
  if (!access.can(HR_ACCESS)) return null

  const items = entries.map(({ id, entry, type, disabled }) => ({
    id,
    label: kindLabel(intl, entry.kind, type),
    disabled,
    reason: disabled ? t('hr.orders.new.notAvailable') : undefined,
    onSelect: () => start(entry, type),
  }))

  // While the registry of the kinds loads, the menu says so instead of opening empty: an empty menu
  // would read as "there is no kind to create".
  const menuItems = kinds.isPending
    ? [
        {
          id: 'loading',
          label: t('hr.orders.new.loading'),
          disabled: true,
          reason: t('hr.orders.new.loadingReason'),
          onSelect: () => undefined,
        },
      ]
    : items

  return (
    <>
      {/* The retry of the error banner re-reads the registry: a dead button is a dead screen (the
          owner checklist 13). */}
      <QueryStateBoundary
        state={kinds.isError ? 'fetch-failure' : 'success'}
        onRetry={() => void kinds.refetch()}
      >
        <NewMenu label={t('hr.orders.new')} data-testid="hr-orders-new" items={menuItems} />
      </QueryStateBoundary>
      {waiting?.start === 'employee_tab' && (
        <HrEmployeeStartDialog
          title={kindLabel(intl, waiting.kind, waiting.type)}
          employee={employee}
          onEmployee={setEmployee}
          onCancel={() => setWaiting(null)}
          onConfirm={() => {
            const tab = waiting.tab ?? 'card'
            const type = waiting.type ? `&type=${encodeURIComponent(waiting.type)}` : ''
            setWaiting(null)
            navigate(`/admin/hr/employees/${encodeURIComponent(employee)}?tab=${encodeURIComponent(tab)}${type}`)
          }}
        />
      )}
      {waiting?.start === 'cancel_order' && (
        <HrCancelOrderDialog
          orderId={order}
          onOrder={setOrder}
          onCancel={() => setWaiting(null)}
          onConfirm={() => {
            const id = order
            setWaiting(null)
            navigate(`/admin/hr/orders/${encodeURIComponent(id ?? '')}?cancel=1`)
          }}
        />
      )}
    </>
  )
}

/** The dialog of the leave and the dismissal: the officer chooses the card with the picker of
 *  T-4741 (the same component the order form uses), and the tab of that card opens. */
function HrEmployeeStartDialog({
  title,
  employee,
  onEmployee,
  onCancel,
  onConfirm,
}: {
  title: string
  employee: string
  onEmployee: (id: string) => void
  onCancel: () => void
  onConfirm: () => void
}): ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  return (
    <Dialog
      open
      title={title}
      subtitle={t('hr.orders.new.pickEmployee')}
      testId="hr-new-order-employee"
      confirmText={t('hr.orders.new.open')}
      confirmDisabled={employee === ''}
      onConfirm={onConfirm}
      onCancel={onCancel}
    >
      <HrEmployeePicker
        name="hr-new-order-employee"
        label={t('hr.order.field.card')}
        value={employee}
        onChange={onEmployee}
      />
    </Dialog>
  )
}

/** The dialog of the cancellation: the approved and printed orders of the register, searched by
 *  number. The list the server reads is the register's own (the newest first); the search narrows
 *  it. The picked order is marked in the table, the table shows the skeleton while the list loads
 *  and the notice of a cut register stays under the list. */
function HrCancelOrderDialog({
  orderId,
  onOrder,
  onCancel,
  onConfirm,
}: {
  orderId: string | null
  onOrder: (id: string | null) => void
  onCancel: () => void
  onConfirm: () => void
}): ReactElement {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useHrQueryKeys()
  const [search, setSearch] = useState('')

  const list = useQuery({
    queryKey: keys.orders({}),
    queryFn: () => hrApi.orders({}),
    retry: false,
  })

  const orders: HrOrder[] = (list.data?.items ?? []).filter(
    (row) => CANCELLABLE.includes(row.state) && (search.trim() === '' || (row.number ?? '').toLowerCase().includes(search.trim().toLowerCase())),
  )

  return (
    <Dialog
      open
      title={t('hr.orders.kind.cancellation')}
      subtitle={t('hr.orders.new.pickOrder')}
      testId="hr-new-order-cancel"
      confirmText={t('hr.orders.new.open')}
      confirmDisabled={orderId === null}
      onConfirm={onConfirm}
      onCancel={onCancel}
    >
      <Field label={t('hr.orders.new.searchNumber')} width="m">
        <input
          name="hr-new-order-number"
          value={search}
          onChange={(e) => setSearch(e.target.value)}
          placeholder={t('hr.orders.new.searchNumberPlaceholder')}
        />
      </Field>
      {list.isError ? (
        <Banner
          tone="danger"
          action={
            <Button variant="secondary" size="sm" onClick={() => void list.refetch()}>
              {t('hr.orders.retry')}
            </Button>
          }
        >
          {t('hr.orders.loadError')}
        </Banner>
      ) : (
        <DataTable
          data={orders}
          isLoading={list.isLoading}
          getRowId={(row) => row.record_id}
          onRowClick={(row) => onOrder(row.record_id)}
          selectedId={orderId}
          rowProps={(row) => ({ 'data-testid': `hr-new-order-cancel-row-${row.record_id}` })}
          emptyMessage={t('hr.orders.new.noOrder')}
          emptyText={t('hr.orders.new.noOrderText')}
          columns={[
            { key: 'number', label: t('hr.orders.column.number'), mono: true, render: (row) => row.number ?? '' },
            { key: 'order_date', label: t('hr.orders.column.date'), mono: true, render: (row) => formatDate(row.order_date, undefined, intl.locale) || '—' },
            { key: 'kind', label: t('hr.orders.column.kind'), render: (row) => t(`hr.orders.kind.${row.kind}`) },
          ]}
        />
      )}
      {list.data?.truncated ? <TruncatedNotice messageId="hr.orders.truncated" count={LIST_CAP} /> : undefined}
    </Dialog>
  )
}
