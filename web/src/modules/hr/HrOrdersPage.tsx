/** HrOrdersPage — the order register (HR slice H2, build row W1; design `docs/bp/hr/h2-order-engine.md` 6,
 *  BP-HR-23). One tab per series (Л/С, К, П) and, inside a tab, the orders of that series with their
 *  number, date, kind, employees and state; a click opens the order.
 *
 *  The register never shows an IIN or a document number (design 6): the employees are shown as a count,
 *  because the list of the server gives the card ids of the order and the short names live on the
 *  register row of the series (a later row joins them). A draft has no number yet: its cell is empty.
 */
import { useState } from 'react'
import { useQuery, keepPreviousData } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { Tabs } from '@/components/ui/Tabs'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { hrApi, type HrOrder } from './hr.api'
import { HrIntlProvider } from './hrMessages'

/** The series of the register (design 6): the tab of each series, Л/С, К and П. */
const SERIES = ['ls', 'k', 'p']

/** The states of an order (design 5.1) and the tone of their pill. */
const TONES: Record<string, StatusTone> = {
  draft: 'neutral',
  executed: 'info',
  approved: 'success',
  printed: 'current',
  closed: 'neutral',
  cancelled: 'danger',
}

/** The cap of the server's list; the notice says it when more rows exist. */
const LIST_CAP = 500

function HrOrdersInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useTenantScopedQueryKeys()
  const navigate = useNavigate()
  const [series, setSeries] = useState('k')
  const [state, setState] = useState('')
  const [year, setYear] = useState('')

  const list = useQuery({
    queryKey: keys.hr.orders({ series, state, year }),
    queryFn: () => hrApi.orders({ series, state: state || undefined, year: year || undefined }),
    // The rows of the last series stay on the screen while the next one is read: the filters of the
    // register do not disappear under the reader when the tab changes.
    placeholderData: keepPreviousData,
    retry: false,
  })

  const orders: HrOrder[] = list.data?.items ?? []
  const status = (list.error as { status?: number } | null | undefined)?.status
  const forbidden = list.isError && (status === 401 || status === 403)
  const state_: 'loading' | 'success' | 'permission-denied' = list.isLoading
    ? 'loading'
    : forbidden
      ? 'permission-denied'
      : 'success'

  return (
    <>
      <PageHeader
        eyebrow={t('hr.eyebrow')}
        title={t('hr.orders.title')}
        lede={t('hr.orders.lede')}
        actions={
          <Button
            variant="primary"
            onClick={() => navigate('/admin/hr/orders/new')}
            data-testid="hr-orders-new"
          >
            {t('hr.orders.new')}
          </Button>
        }
      />
      <QueryStateBoundary state={state_} onRetry={() => void list.refetch()}>
        {list.isError && !forbidden && (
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
        )}
        {!list.isError && (
          <>
            <Tabs
              idPrefix="hr-orders-series"
              items={SERIES.map((s) => ({ id: s, label: t(`hr.orders.series.${s}`) }))}
              selected={series}
              onChange={setSeries}
            />
            <div className="lf-toolbar">
              <Select
                name="hr-orders-filter-state"
                label={t('hr.orders.filter.state')}
                value={state}
                onChange={setState}
                width="s"
                options={[
                  { value: '', label: t('hr.orders.all') },
                  ...['draft', 'executed', 'approved', 'printed', 'closed', 'cancelled'].map((s) => ({
                    value: s,
                    label: t(`hr.orders.state.${s}`),
                  })),
                ]}
              />
              <Select
                name="hr-orders-filter-year"
                label={t('hr.orders.filter.year')}
                value={year}
                onChange={setYear}
                width="s"
                options={[
                  { value: '', label: t('hr.orders.all') },
                  ...Array.from({ length: 6 }, (_, i) => String(new Date().getFullYear() - i)).map((y) => ({
                    value: y,
                    label: y,
                  })),
                ]}
              />
            </div>
            {list.data?.truncated && (
              <TruncatedNotice messageId="hr.orders.truncated" count={LIST_CAP} />
            )}
            <DataTable
              data={orders}
              getRowId={(row) => row.record_id}
              onRowClick={(row) => navigate(`/admin/hr/orders/${row.record_id}`)}
              emptyMessage={t('hr.orders.empty.title')}
              emptyText={t('hr.orders.empty.text')}
              columns={[
                {
                  key: 'number',
                  label: t('hr.orders.column.number'),
                  mono: true,
                  render: (row) => row.number ?? '',
                },
                {
                  key: 'order_date',
                  label: t('hr.orders.column.date'),
                  mono: true,
                  render: (row) => row.order_date,
                },
                {
                  key: 'kind',
                  label: t('hr.orders.column.kind'),
                  render: (row) => t(`hr.orders.kind.${row.kind}`),
                },
                {
                  key: 'employees',
                  label: t('hr.orders.column.employees'),
                  mono: true,
                  render: (row) => String((row.employees ?? []).length),
                },
                {
                  key: 'state',
                  label: t('hr.orders.column.state'),
                  render: (row) => (
                    <StatusPill tone={TONES[row.state] ?? 'neutral'} data-testid={`hr-order-state-${row.record_id}`}>
                      {t(`hr.orders.state.${row.state}`)}
                    </StatusPill>
                  ),
                },
              ]}
            />
          </>
        )}
      </QueryStateBoundary>
    </>
  )
}

export default function HrOrdersPage() {
  return (
    <HrIntlProvider>
      <HrOrdersInner />
    </HrIntlProvider>
  )
}
