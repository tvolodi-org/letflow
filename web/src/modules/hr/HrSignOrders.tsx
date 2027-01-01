/** HrSignOrders — the order register as the director reads it (T-4699, owner decision of 15 Dec 2026: no
 *  separate screen, no cross-module inbox; BP-HR-72, design `docs/bp/hr/h7-bonus-director-open-processes.md` D3).
 *
 *  A user who holds `HrOrdersSignRead` and NOT `HrAccess` opens the SAME register (route `admin/hr/orders`)
 *  READ-ONLY: the list is `GET /orders-for-signature` (approved and printed orders, oldest first), the ready
 *  filter "Waiting for signature" is ON, and the order opens in the detail pane with the printed fields the
 *  server returns and NOTHING else of the card. The one action is Print (`POST .../print`: the state of the
 *  order stays). No create, edit, approve, execute, close, cancel or delete control renders at all.
 *  A refusal of the server is the 404 of a record that does not exist: the ordinary not-found state.
 *
 *  REQ-950 (T-5329): the panel draws what the answer of the sign-read route carries — the names of the
 *  employees (the server sends them as ONE string), the lines of the order (a table under the fields: the
 *  number of the line, the short name of the employee and the amount), the days of a weekend work (a table
 *  of the date and the hours of every day) and EVERY key of the kind of the order the answer carries (the
 *  transfer, the cancellation, the weekend work, the overtime, the business trip, the dismissal and the
 *  hiring). A key the answer does not carry is not drawn, and an order of a kind without lines shows no
 *  table of lines at all.
 *
 *  A field of the kind is drawn whenever the answer carries the key, even when the value is the empty
 *  string (the consent of a weekend work is a tick: the server sends "+" when the consent was obtained
 *  and "" when it was not). The empty value is drawn as a dash, so the director reads "no consent" and
 *  not "no data". */
import { Fragment, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill } from '@/components/ui/StatusPill'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { usePdfDownload } from '@/hooks/usePdfDownload'
import { parseFilename } from '@/lib/parseFilename'
import { getUiLocale } from '@/i18n/uiLocaleStore'
import { hrApi, HR_ORDER_TONES, type HrSignOrder } from './hr.api'
import { useHrQueryKeys } from './hrQueryKeys'
import { HrPrintMenu } from './HrPrintMenu'
import { printErrorId, type PrintFormat, type PrintLang } from './hrPrint'
import { formatDate } from '@/i18n/format'

/** The ready filter of the register: the orders that wait for a signature are the approved and the printed. */
const WAITING = 'waiting'
const FILTER_STATES = ['approved', 'printed']

/** The printed fields the detail pane shows, in this order; a field the order does not carry is not shown. */
const FIELDS = [
  'org_name',
  'number',
  'order_date',
  'basis',
  'reason',
  'employee',
  'position',
  'unit',
  'start_date',
  'salary',
  'probation',
  'legal_basis',
  'leave_type',
  'date_from',
  'date_to',
  'days',
  'pay_month',
  'termination_date',
  'place',
  'signer',
  'signer_position',
]

/** The fields of the KIND of the order (REQ-950, T-5329): every key the print of that kind builds
 *  (`lib/letflow/modules/hr/order_print.ex::data/3`), kind by kind. The answer carries the keys of
 *  the kind of the order it is, so a key of another kind is not in the answer and is not drawn.
 *
 *  A field of the kind is drawn whenever the ANSWER CARRIES THE KEY, even when the value is the
 *  empty string: the consent of a weekend work is a tick (the server sends `"+"` when the consent
 *  was obtained and `""` when it was not), so its empty value is a value of the field and not the
 *  absence of it. The empty value is drawn as the mark of an empty field (the dash of the shared
 *  `RegistryFields`), so the director reads "no consent" and not "no data".
 *
 *  The two keys the answer carries as ROWS are not here: the lines of the order and the days of a
 *  weekend work are tables under the fields. */
const KIND_FIELDS: Record<string, string[]> = {
  // the hiring order
  hiring: [
    'place',
    'employee',
    'position',
    'unit',
    'start_date',
    'salary',
    'salary_words',
    'probation',
    'legal_basis',
    'acquaintance',
  ],
  // the dismissal order
  dismissal: [
    'place',
    'employee',
    'position',
    'unit',
    'termination_date',
    'contract_number',
    'contract_date',
    'compensation_days',
    'compensation_days_words',
    'compensation_amount',
    'compensation_amount_words',
    'basis_date',
    'basis_number',
  ],
  // the leave order
  leave: [
    'place',
    'employee',
    'position',
    'unit',
    'leave_type',
    'date_from',
    'date_to',
    'days',
    'pay_month',
    'acquaintance',
  ],
  // the cancelling order
  cancellation: ['cancels_number', 'cancels_date'],
  // the weekend work
  weekend_work: ['consent', 'pay_note'],
  // the overtime order
  overtime: ['work_date', 'work_hours', 'pay_multiplier'],
  // the business trip
  business_trip: [
    'destination',
    'purpose',
    'trip_from',
    'trip_to',
    'trip_days',
    'daily_rate',
    'expense_lines',
  ],
  // the transfer order
  transfer: ['new_unit', 'new_position', 'from_date'],
  // the bonus order has no field of its own: its lines are a table
  bonus: [],
}

/** The fields of the kinds in the order they are drawn: the keys of the kinds that the common
 *  fields above do not carry already (a key that is a field of a kind and a common field at once
 *  keeps its place in the common list). */
const KIND_KEYS = [...new Set(Object.values(KIND_FIELDS).flat())].filter((key) => !FIELDS.includes(key))

/** The mark of a field whose value is the empty string: the field is there and it is empty (the
 *  mark of the shared `RegistryFields`). */
const EMPTY_VALUE = '—'

const PRINT_DATE_VALUE = /^\d{2}\.\d{2}\.\d{4}$/

const printLang = (): PrintLang => (getUiLocale() === 'kk' ? 'kk' : 'ru')

function scalar(v: unknown): string | null {
  if (typeof v === 'string') return v === '' ? null : v
  if (typeof v === 'number') return String(v)
  return null
}

/** The answer carries the key: the value is there, empty or not. A key the answer does not carry
 *  is not drawn at all. */
function carried(v: unknown): boolean {
  return typeof v === 'string' || typeof v === 'number'
}

/** The names of the employees of the order: the server sends them as ONE string (the short names
 *  joined with a comma, `lib/letflow/modules/hr/order_print.ex::data/3`), so the panel draws that
 *  string as it is. A list of names is joined the same way. */
function employeeNames(value: unknown): string | null {
  if (typeof value === 'string') return value === '' ? null : value
  if (Array.isArray(value)) {
    const names = value.map(scalar).filter((name): name is string => name != null)
    return names.length > 0 ? names.join(', ') : null
  }
  return null
}

/** One row of the lines of the order: the number of the line, the short name of the employee of
 *  the line and the amount of the line, as the server sends them. */
interface SignLine {
  no: string
  employee: string
  amount: string
}

/** The lines of the order (a bonus order): the answer carries them as a list of rows. */
function signLines(value: unknown): SignLine[] {
  if (!Array.isArray(value)) return []
  return value.flatMap((row, index) => {
    if (typeof row !== 'object' || row === null) return []
    const line = row as Record<string, unknown>
    return [
      {
        no: text(line.no, String(index + 1)),
        employee: text(line.employee, ''),
        amount: text(line.amount, ''),
      },
    ]
  })
}

/** One row of the days of a weekend work: the number of the day, the date and the hours. */
interface SignDay {
  no: string
  date: string
  hours: string
}

/** The days of a weekend work: the answer carries them as a list of rows. */
function signDays(value: unknown): SignDay[] {
  if (!Array.isArray(value)) return []
  return value.flatMap((row, index) => {
    if (typeof row !== 'object' || row === null) return []
    const day = row as Record<string, unknown>
    return [
      {
        no: text(day.no, String(index + 1)),
        date: text(day.date, ''),
        hours: text(day.hours, ''),
      },
    ]
  })
}

/** A text of the answer, or the fallback when the answer holds none. */
function text(value: unknown, fallback: string): string {
  return typeof value === 'string' && value !== '' ? value : fallback
}

function SignOrderPanel({ id }: { id: string }) {
  const intl = useIntl()
  const t = (m: string) => intl.formatMessage({ id: m })
  const keys = useHrQueryKeys()
  const lang = printLang()
  const order = useQuery({
    queryKey: keys.signOrder(id, lang),
    queryFn: () => hrApi.signOrder(id, lang),
    retry: false,
  })
  const pdf = usePdfDownload(parseFilename)
  const loaded: HrSignOrder | undefined = order.data
  const status = (order.error as { status?: number } | null | undefined)?.status
  // Every refusal of the server is the plain 404 of a record that does not exist.
  const notFound = order.isError && (status === 404 || status === 403 || status === 401)
  // The names of the employees (the server sends them as one string), the lines of the order and
  // the days of a weekend work (the answer carries them as rows).
  const names = loaded ? employeeNames(loaded.employees) : null
  const lines = loaded ? signLines(loaded.lines) : []
  const days = loaded ? signDays(loaded.dates) : []
  // The fields of the kind of THIS order: the answer carries them, so they are drawn even when the
  // value is the empty string.
  const kindFields = loaded ? (KIND_FIELDS[loaded.kind] ?? []) : []

  const field = (key: string) => {
    const raw = loaded ? loaded[key] : undefined
    const value = loaded ? scalar(raw) : null
    // A field of the kind is drawn whenever the answer carries the key, even when the value is the
    // empty string: the consent of a weekend work is a tick, so its empty value is a value of the
    // field and not the absence of it. A field of another kind is not in the answer at all.
    if (value == null && !(kindFields.includes(key) && carried(raw))) return null
    return (
      <Fragment key={key}>
        <dt>{t(`hr.sign.field.${key}`)}</dt>
        {/* a date of the print data (DD.MM.YYYY) is shown as every date of the screen; a date in words stays */}
        <dd data-testid={`hr-sign-order-field-${key}`}>
          {value === null ? EMPTY_VALUE : PRINT_DATE_VALUE.test(value) ? formatDate(value, undefined, intl.locale) : value}
        </dd>
      </Fragment>
    )
  }

  return (
    <>
      <DetailHeader
        title={loaded ? t(`hr.orders.kind.${loaded.kind}`) : t('hr.order.title')}
        status={
          loaded ? (
            <StatusPill tone={HR_ORDER_TONES[loaded.state] ?? 'neutral'} data-testid="hr-sign-order-state">
              {t(`hr.orders.state.${loaded.state}`)}
            </StatusPill>
          ) : undefined
        }
        actions={
          loaded ? (
            <HrPrintMenu
              key={loaded.id}
              label={t('hr.print.card')}
              testId="hr-sign-order-print"
              groups={[{ id: 'filled' }]}
              busy={pdf.busyKey !== null}
              wordOnly={pdf.wordOnly}
              onPick={(_g, format: PrintFormat, l: PrintLang) =>
                void pdf.run(
                  `${loaded.id}-${format}-${l}`,
                  () => hrApi.printSignOrder(loaded.id, format, l),
                  `${loaded.id}.${format}`,
                  printErrorId,
                  format === 'pdf'
                    ? { fetch: () => hrApi.printSignOrder(loaded.id, 'docx', l), fallbackName: `${loaded.id}.docx` }
                    : undefined,
                )
              }
            />
          ) : undefined
        }
      />
      <QueryStateBoundary state={order.isLoading ? 'loading' : 'success'} onRetry={() => void order.refetch()}>
        {notFound && <Banner tone="info">{t('hr.order.loadError')}</Banner>}
        {order.isError && !notFound && <Banner tone="danger">{t('hr.order.loadError')}</Banner>}
        {pdf.error !== null && <Banner tone="danger">{t(pdf.error)}</Banner>}
        {loaded && (
          <>
            <dl className="lf-dl" data-testid="hr-sign-order-fields">
              {typeof loaded.title === 'string' && loaded.title !== '' && (
                <>
                  <dt>{t('hr.sign.field.title')}</dt>
                  <dd>{loaded.title}</dd>
                </>
              )}
              {FIELDS.map((key) => field(key))}
              {names !== null && (
                <>
                  <dt>{t('hr.sign.field.employees')}</dt>
                  <dd data-testid="hr-sign-order-employees">{names}</dd>
                </>
              )}
              {KIND_KEYS.map((key) => field(key))}
            </dl>
            {days.length > 0 && (
              <section className="lf-card" aria-labelledby="hr-sign-order-days-title" data-testid="hr-sign-order-days">
                <div className="lf-card__head">
                  <h3 className="lf-card__title" id="hr-sign-order-days-title">
                    {t('hr.sign.field.dates')}
                  </h3>
                </div>
                <div className="lf-card__body">
                  <DataTable
                    data={days}
                    getRowId={(row) => row.no}
                    emptyMessage={t('hr.sign.field.dates_empty')}
                    columns={[
                      {
                        key: 'no',
                        label: '',
                        mono: true,
                        // the number of a day is the position of the row in this table: it carries
                        // no word of its own
                        hideStackLabel: true,
                        render: (row) => row.no,
                      },
                      { key: 'date', label: t('hr.sign.field.date'), mono: true, render: (row) => formatDate(row.date, undefined, intl.locale) || '—' },
                      { key: 'hours', label: t('hr.sign.field.hours'), mono: true, render: (row) => row.hours },
                    ]}
                  />
                </div>
              </section>
            )}
            {lines.length > 0 && (
              <section className="lf-card" aria-labelledby="hr-sign-order-lines-title" data-testid="hr-sign-order-lines">
                <div className="lf-card__head">
                  <h3 className="lf-card__title" id="hr-sign-order-lines-title">
                    {t('hr.sign.field.lines')}
                  </h3>
                </div>
                <div className="lf-card__body">
                  <DataTable
                    data={lines}
                    getRowId={(row) => row.no}
                    emptyMessage={t('hr.sign.field.lines_empty')}
                    columns={[
                      {
                        key: 'no',
                        label: '',
                        mono: true,
                        // the number of a line is the position of the row in this table: it carries
                        // no word of its own
                        hideStackLabel: true,
                        render: (row) => row.no,
                      },
                      {
                        key: 'employee',
                        label: t('hr.sign.field.line_employee'),
                        render: (row) => row.employee,
                      },
                      {
                        key: 'amount',
                        label: t('hr.sign.field.line_amount'),
                        mono: true,
                        render: (row) => row.amount,
                      },
                    ]}
                  />
                </div>
              </section>
            )}
          </>
        )}
      </QueryStateBoundary>
    </>
  )
}

export function HrSignOrdersInner({ orderId }: { orderId?: string }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const keys = useHrQueryKeys()
  const navigate = useNavigate()
  const [filter, setFilter] = useState(WAITING)
  const [picked, setPicked] = useState<string | null>(orderId ?? null)

  const list = useQuery({
    queryKey: keys.signOrders(),
    queryFn: () => hrApi.signOrders(),
    retry: false,
  })
  const rows = (list.data?.items ?? []).filter((r) => filter === WAITING || r.state === filter)
  const status = (list.error as { status?: number } | null | undefined)?.status
  const forbidden = list.isError && (status === 401 || status === 403 || status === 404)

  const open = (id: string): void => {
    setPicked(id)
    navigate(`/admin/hr/orders/${id}`)
  }
  const close = (): void => {
    setPicked(null)
    navigate('/admin/hr/orders')
  }

  return (
    <>
      <PageHeader eyebrow={t('hr.eyebrow')} title={t('hr.sign.title')} lede={t('hr.sign.lede')} primary={null} />
      <QueryStateBoundary state={forbidden ? 'permission-denied' : 'success'}>
        <ListDetail
          screen="hr.orders"
          listLabel={t('hr.sign.listPane')}
          listDefault={55}
          listMin={360}
          defaultSelectId={rows[0]?.id ?? null}
          onDefaultSelect={(id) => setPicked(id)}
          detailOpen={picked != null}
          onClose={close}
          tools={
            <div className="lf-toolbar">
              <Select
                name="hr-sign-filter-state"
                label={t('hr.orders.filter.state')}
                value={filter}
                onChange={setFilter}
                width="m"
                options={[
                  { value: WAITING, label: t('hr.sign.filter.waiting') },
                  ...FILTER_STATES.map((s) => ({ value: s, label: t(`hr.orders.state.${s}`) })),
                ]}
              />
            </div>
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
                  data={rows}
                  getRowId={(row) => row.id}
                  onRowClick={(row) => open(row.id)}
                  emptyMessage={t('hr.sign.empty.title')}
                  emptyText={t('hr.sign.empty.text')}
                  columns={[
                    { key: 'kind', label: t('hr.orders.column.kind'), render: (row) => t(`hr.orders.kind.${row.kind}`) },
                    { key: 'number', label: t('hr.orders.column.number'), mono: true, render: (row) => row.number ?? '' },
                    { key: 'order_date', label: t('hr.orders.column.date'), mono: true, render: (row) => formatDate(row.order_date, undefined, intl.locale) || '—' },
                    { key: 'employee', label: t('hr.orders.column.employees'), render: (row) => row.employee },
                    {
                      key: 'state',
                      label: t('hr.orders.column.state'),
                      render: (row) => (
                        <StatusPill tone={HR_ORDER_TONES[row.state] ?? 'neutral'} data-testid={`hr-order-state-${row.id}`}>
                          {t(`hr.orders.state.${row.state}`)}
                        </StatusPill>
                      ),
                    },
                  ]}
                />
              )}
            </QueryStateBoundary>
          }
          listFooter={list.data?.truncated ? <TruncatedNotice messageId="hr.orders.truncated" count={500} /> : undefined}
          detail={picked != null ? <SignOrderPanel key={picked} id={picked} /> : null}
        />
      </QueryStateBoundary>
    </>
  )
}
