/** HrOrdersPage — the order register (HR slice H2, build row W1; design `docs/bp/hr/h2-order-engine.md` 6,
 *  BP-HR-23). One tab per series (Л/С, К, П) and, inside a tab, the orders of that series with their
 *  number, date, kind, employees and state.
 *
 *  The register is the list of the design system's ListDetail (the rule 2a: one record is read and
 *  written in the pane of the list, never on a page of its own): the list pane holds the table of the
 *  series, the detail pane holds the order that is open — the one the route names, the one the reader
 *  clicks or the new draft the officer writes. The route of the order is the way back to it.
 *
 *  The register never shows an IIN or a document number (design 6): the employees are shown as a count,
 *  because the list of the server gives the card ids of the order and the short names live on the
 *  register row of the series (a later row joins them). A draft has no number yet: its cell is empty.
 *
 *  "Print empty form" in the header gives the empty form of each kind that has a print form: the menu
 *  lists the NAMES of the ten forms (REQ-938, the shared print action) and choosing a name opens the
 *  shared preview dialog -- the preview of the form in the chosen language, save PDF, save Word and
 *  print.
 */
import { useEffect, useState } from 'react'
import { useQuery, keepPreviousData } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate, useSearchParams } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { useHrQueryKeys } from './hrQueryKeys'
import { HrSignOrdersInner } from './HrSignOrders'
import { HR_ACCESS, HR_ORDERS_SIGN_READ } from './hrPermissions'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { FilterBar } from '@/components/ui/FilterBar'
import { usePhoneLayout } from '@/components/ui/layout/usePhoneLayout'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { OwnTemplateWordOnly } from '@/components/ui/OwnTemplateWordOnly'
import { PrintAction } from '@/components/ui/PrintPreviewDialog'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { Tabs } from '@/components/ui/Tabs'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { usePdfDownload } from '@/hooks/usePdfDownload'
import { parseFilename } from '@/lib/parseFilename'
import { getUiLocale, useUiLocale } from '@/i18n/uiLocaleStore'
import { hrApi, type HrOrder } from './hr.api'
import { HrNewOrderMenu } from './HrNewOrderMenu'
import HrOrderPage from './HrOrderPage'
import { HrIntlProvider } from './hrMessages'
import { printErrorId } from './hrPrint'
import { emptyOrderPrintDocuments } from './hrPrintDocuments'
import { formatDate } from '@/i18n/format'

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

/** The value of the ready filter "Waiting for signature" of the state select. */
const WAITING = 'waiting'

function HrOrdersInner({ orderId, newOrder }: { orderId?: string; newOrder?: boolean }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useHrQueryKeys()
  const navigate = useNavigate()
  /** The address of a new draft carries the kind and the employee of the card that opened it (HR slice H7,
   *  build row H7-3): "New document" of the employee card opens the draft form with that employee already
   *  in the first line. The register's own "New order" button carries neither. */
  const [params] = useSearchParams()
  const draftKind = params.get('kind') ?? undefined
  const draftEmployee = params.get('employee') ?? undefined
  /** The address may ask for the cancelling section of the order that is open (T-4750: the "New order"
   *  menu of the register opens the cancel of the order the officer chose). */
  const openCancel = params.get('cancel') === '1'
  const [series, setSeries] = useState('k')
  const [state, setState] = useState('')
  const [year, setYear] = useState('')
  /** The order that is open in the detail pane: the one the route names, the one the reader clicks. */
  const [picked, setPicked] = useState<string | null>(orderId ?? null)
  /** True while the officer writes a new draft in the detail pane. */
  const [creating, setCreating] = useState(newOrder ?? false)
  /** The download of the printed register of the series that is open. */
  const register = usePdfDownload(parseFilename)
  const phone = usePhoneLayout()
  /** Counts the drafts the officer starts: it is part of the key of the draft form, so "New order" always
   *  mounts an empty form and no value of the last draft or of the open order is carried over. */
  const [draftSeq, setDraftSeq] = useState(0)

  // The route names the order that is open: a new route opens the draft, the route of an order opens it.
  useEffect(() => {
    if (orderId) setPicked(orderId)
  }, [orderId])
  useEffect(() => {
    setCreating(newOrder ?? false)
  }, [newOrder])

  const list = useQuery({
    queryKey: keys.orders({ series, state: state === WAITING ? '' : state, year }),
    queryFn: () => hrApi.orders({ series, state: state === WAITING ? undefined : state || undefined, year: year || undefined }),
    // The rows of the last series stay on the screen while the next one is read: the filters of the
    // register do not disappear under the reader when the tab changes.
    placeholderData: keepPreviousData,
    retry: false,
  })

  /** The language of the interface: the preview of the empty form opens in it when the form has it
   *  (the HR print routes know Russian and Kazakh only). */
  const locale = useUiLocale()
  /** The refusal of a print of an empty form (BP-HR-21): the shared dialog shows the message id of the
   *  module in its own banner. */
  const [printError, setPrintError] = useState<string | null>(null)

  /** The ready filter "Waiting for signature" (T-4699): the approved and printed orders, oldest first. */
  const orders: HrOrder[] =
    state === WAITING
      ? (list.data?.items ?? [])
          .filter((o) => o.state === 'approved' || o.state === 'printed')
          .sort((a, b) => a.order_date.localeCompare(b.order_date))
      : (list.data?.items ?? [])
  const status = (list.error as { status?: number } | null | undefined)?.status
  const forbidden = list.isError && (status === 401 || status === 403)

  /** The order of a row opens in the detail pane, and the route names it. */
  const open = (id: string): void => {
    setPicked(id)
    setCreating(false)
    navigate(`/admin/hr/orders/${id}`)
  }
  /** The detail pane closes: the route names the register alone. */
  const close = (): void => {
    setPicked(null)
    setCreating(false)
    navigate('/admin/hr/orders')
  }
  /** The new draft opens in the detail pane of the register; the route names the kind of it. */
  const startNew = (kind: string): void => {
    setPicked(null)
    setCreating(true)
    setDraftSeq((n) => n + 1)
    navigate(`/admin/hr/orders/new?kind=${encodeURIComponent(kind)}`)
  }

  /**
   * The printed register of the series that is open: the same rows the list shows (the tab, the
   * state and the year filters), one line per order -- the number, the date, the kind, the
   * employees and the state, never an IIN. The print language is the UI language (kk UI kk, else
   * ru: the official forms exist in ru and kk only).
   */
  const printRegister = (): void => {
    const filters = {
      series,
      state: state === WAITING ? undefined : state || undefined,
      year: year || undefined,
      lang: (getUiLocale() === 'kk' ? 'kk' : 'ru') as 'kk' | 'ru',
    }
    void register.run(
      'register',
      () => hrApi.printRegister(filters),
      `register-${series}.pdf`,
      () => 'hr.orders.printError',
      { fetch: () => hrApi.printRegister({ ...filters, format: 'docx' }), fallbackName: `register-${series}.docx` },
    )
  }
  // The offer of a Word file belongs to the filters it was asked for.
  const resetRegister = register.reset
  useEffect(() => resetRegister(), [series, state, year, resetRegister])

  const detail = creating ? (
    <HrOrderPage
      key={`new:${draftSeq}:${draftKind ?? ''}:${draftEmployee ?? ''}`}
      kind={draftKind}
      prefillEmployee={draftEmployee}
    />
  ) : picked != null ? (
    <HrOrderPage key={`order:${picked}`} orderId={picked} openCancel={openCancel} />
  ) : null

  return (
    <>
      <PageHeader
        eyebrow={t('hr.eyebrow')}
        title={t('hr.orders.title')}
        lede={t('hr.orders.lede')}
        // A refused register shows no action (the rule 3 of the design system, the owner checklist 13:
        // no dead button): the officer without the HR permission cannot read the orders, so the print
        // of the register, the empty forms and the new order are not offered next to the refusal of
        // the server — they would only fail on it. The same shape as the hirings screen
        // (HrHiringsPage, the build row B8 of T-4439).
        primary={forbidden ? null : <HrNewOrderMenu onDraft={startNew} />}
        more={
          forbidden
            ? undefined
            : [
                <Button
                  key="register"
                  variant="secondary"
                  onClick={printRegister}
                  disabled={register.busyKey !== null}
                  data-testid="hr-orders-print-register"
                >
                  {t('hr.orders.printRegister')}
                </Button>,
                // On a phone the offer of the Word file stands on the page: the "⋯" menu is closed by then.
                ...(register.wordOnly !== null && !phone
                  ? [<OwnTemplateWordOnly key="word" offer={register.wordOnly} busy={register.busyKey !== null} />]
                  : []),
                <PrintAction
                  key="empty"
                  label={t('hr.print.empty')}
                  testId="hr-orders-print-empty"
                  documents={emptyOrderPrintDocuments(t)}
                  defaultLocale={locale}
                  errorId={printError ?? undefined}
                  onError={err => setPrintError(printErrorId(err))}
                />,
              ]
        }
      />
      {phone && !forbidden && register.wordOnly !== null && (
        <OwnTemplateWordOnly offer={register.wordOnly} busy={register.busyKey !== null} />
      )}
      {register.error !== null && <Banner tone="danger">{t(register.error)}</Banner>}
      <QueryStateBoundary state={forbidden ? 'permission-denied' : 'success'}>
        <ListDetail
          screen="hr.orders"
          listLabel={t('hr.orders.listPane')}
          listDefault={55}
          listMin={360}
          defaultSelectId={orders[0]?.record_id ?? null}
          onDefaultSelect={(id) => setPicked(id)}
          detailOpen={detail != null}
          onClose={close}
          tools={
            <>
              <Tabs
                idPrefix="hr-orders-series"
                items={SERIES.map((s) => ({ id: s, label: t(`hr.orders.series.${s}`) }))}
                selected={series}
                onChange={setSeries}
              />
              <FilterBar
                {...(phone
                  ? {
                      activeCount: [state, year].filter((v) => v !== '').length,
                      onClear: () => {
                        setState('')
                        setYear('')
                      },
                    }
                  : {})}
              >
                <Select
                  name="hr-orders-filter-state"
                  label={t('hr.orders.filter.state')}
                  value={state}
                  onChange={setState}
                  width="s"
                  options={[
                    { value: '', label: t('hr.orders.all') },
                    { value: WAITING, label: t('hr.sign.filter.waiting') },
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
              </FilterBar>
            </>
          }
          list={
            <QueryStateBoundary state={list.isLoading ? 'loading' : 'success'} onRetry={() => void list.refetch()}>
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
                  getRowId={(row) => row.record_id}
                  onRowClick={(row) => open(row.record_id)}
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
                      render: (row) => formatDate(row.order_date, undefined, intl.locale) || '—',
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
                        <StatusPill
                          tone={TONES[row.state] ?? 'neutral'}
                          data-testid={`hr-order-state-${row.record_id}`}
                        >
                          {t(`hr.orders.state.${row.state}`)}
                        </StatusPill>
                      ),
                    },
                  ]}
                />
              )}
            </QueryStateBoundary>
          }
          listFooter={
            list.data?.truncated ? <TruncatedNotice messageId="hr.orders.truncated" count={LIST_CAP} /> : undefined
          }
          detail={detail}
        />
      </QueryStateBoundary>
    </>
  )
}

export default function HrOrdersPage(props: { orderId?: string; newOrder?: boolean }) {
  const access = useAccess()
  // T-4699: a holder of the director's read WITHOUT the HR access opens the same register read-only.
  const director = access.can(HR_ORDERS_SIGN_READ) && !access.can(HR_ACCESS)
  return (
    <HrIntlProvider>
      {director ? <HrSignOrdersInner orderId={props.orderId} /> : <HrOrdersInner {...props} />}
    </HrIntlProvider>
  )
}
