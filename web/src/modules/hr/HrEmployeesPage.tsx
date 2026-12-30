/** HrEmployeesPage — the employee cards of the company (HR slice H1, build row W2; BP-HR-03).
 *
 *  The list of the Chief HR Officer: the cards of this company, one search box for the personnel number, the
 *  start of the surname or the IIN, and the way to a new employee. The rows show readable values (the personnel number, the
 *  name, the unit and the position by name), never a raw id.
 *
 *  The screen is the list of the design system's ListDetail (the rule 2a: one record is read and written in
 *  the pane of the list, never on a page of its own): the list pane holds the table of the cards, the detail
 *  pane holds the card that is open — the one the route names, the one the reader clicks, or the new employee
 *  the officer writes. The route of the card is the way back to it.
 *
 *  The current item of the list (SR-20): the row of the card that is open is marked (`is-selected` and
 *  `aria-current`, the mark the tables of the other modules use). The mark follows the route — the address
 *  names the card the officer opened — so it moves with the card and survives a reload of the list.
 *
 *  The permission of the list is `HrAccess`, which the Chief HR Officer list grants at the request edge
 *  (`Letflow.Api.HrOfficers`). A caller without it gets the same 404 as for an unknown card (INV-5): the screen
 *  says the card does not exist and shows nothing of the company.
 *
 *  Invented people only (D-261): the screen carries no name of a real person. */
import { useEffect, useState } from 'react'
import { useInfiniteQuery } from '@tanstack/react-query'
import { X } from 'lucide-react'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useHrQueryKeys } from './hrQueryKeys'
import { useHrPrintLanguages } from '@/hooks/useHrPrintLanguages'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DataTable } from '@/components/ui/DataTable'
import { Field } from '@/components/ui/Field'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { PrintAction } from '@/components/ui/PrintPreviewDialog'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import HrEmployeeCardPage, { type HrCardTab } from './HrEmployeeCardPage'
import HrEmployeeCreatePage from './HrEmployeeCreatePage'
import type { DismissalType } from './hrDismissal.api'
import { pickerFilters } from './HrEmployeePicker'
import { hrEmployeesApi, hrRefusal, type HrCard, type HrEmployeeFilter } from './hrEmployees.api'
import { hrApi } from './hr.api'
import { HrIntlProvider } from './hrMessages'
import { printErrorId } from './hrPrint'
import { cardPrintDocuments } from './hrPrintDocuments'

/** The page of the list: the server caps a page at 50 rows and answers the cursor of the next one, so the
 *  officer pages through the list with the button under it. */
const PAGE_SIZE = 50

/** The tone of a status pill: the word carries the meaning, the colour only supports it. */
function statusTone(status: string | null | undefined): StatusTone {
  if (status === 'working') return 'success'
  if (status === 'candidate') return 'info'
  return 'neutral'
}

/** The name of a person: the three parts of the card, as the org employee keeps them (A-30). */
function fullName(card: HrCard): string {
  return [card.surname, card.name, card.patronymic].filter(Boolean).join(' ')
}

/** The cursor of each query of one search: `null` reads the first page, `undefined` means that query has no
 *  more rows. */
type SearchCursors = (string | null | undefined)[]

/** One page of the list for the text of the search box. The box reads the text the way the employee picker does
 *  (`pickerFilters`): 12 digits are an IIN, anything else is a personnel number AND the start of a surname, so
 *  two queries are read and their rows are joined. An empty text is the whole list. */
async function readCards(filters: HrEmployeeFilter[], archived: boolean, cursors: SearchCursors) {
  const pages = await Promise.all(
    filters.map((filter, i) =>
      cursors[i] === undefined
        ? null
        : hrEmployeesApi.list(
            { ...filter, ...(archived ? { archived: 'true' as const } : {}) },
            { limit: PAGE_SIZE, cursor: cursors[i] },
          ),
    ),
  )
  return {
    items: pages.flatMap(page => page?.items ?? []),
    next: pages.map(page => page?.next_cursor ?? undefined) as SearchCursors,
  }
}

function HrEmployeesInner({
  employeeId,
  newEmployee,
  initialSearch,
  initialTab,
  initialDismissalType,
}: {
  employeeId?: string
  newEmployee?: boolean
  initialSearch?: string
  initialTab?: HrCardTab
  /** The type of the dismissal the tab opens with (T-4750: the "New order" menu of the register
   *  opens the dismissal of a kind at its form). */
  initialDismissalType?: DismissalType
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useHrQueryKeys()
  // T-5464: the card documents whose languages come out of ONE file (the labour contract).
  const printLanguages = useHrPrintLanguages({
    readKey: keys.printLanguages(),
    read: hrApi.printLanguages,
  })
  const navigate = useNavigate()
  const org = useHrOrgOptions(useHrQueryKeys())
  /** The language of the interface: the print dialog opens in it when the document has it (REQ-938). */
  const uiLocale = useUiLocale()

  const [value, setValue] = useState(initialSearch ?? '')
  /** T-4742: the archived cards are hidden unless the officer asks for them. */
  const [showArchived, setShowArchived] = useState(false)
  const [applied, setApplied] = useState((initialSearch ?? '').trim())
  /** The card that is open in the detail pane: the one the route names, the one the reader clicks. */
  const [picked, setPicked] = useState<string | null>(employeeId ?? null)
  /** The EMPTY print of the documents of the card (BP-HR-35): the layout with every value blank. It
   *  needs no card, so it sits on the list of the cards (the FILLED print is on the card itself). The
   *  menu lists the NAMES of the six documents and the shared dialog prints the chosen one (REQ-938).
   *  A refused print keeps the message id of the module: the dialog shows it in its own banner. */
  const [printError, setPrintError] = useState<string | null>(null)
  /** True while the officer writes a new employee in the detail pane. */
  const [creating, setCreating] = useState(newEmployee ?? false)
  /** True while the form of the pane holds an unsaved change: the Escape key belongs to the form then, not to
   *  the pane (a close would drop what the officer wrote). */
  const [formDirty, setFormDirty] = useState(false)

  // The route names the card that is open: the route of a card opens it, the route of the list closes it, the
  // route of a new employee opens the form of a new employee.
  useEffect(() => {
    setPicked(employeeId ?? null)
  }, [employeeId])
  useEffect(() => {
    setCreating(newEmployee ?? false)
  }, [newEmployee])

  const filters: HrEmployeeFilter[] = applied === '' ? [{}] : pickerFilters(applied)
  const list = useInfiniteQuery({
    queryKey: keys.employees(`search:${applied}:${showArchived ? 'archived' : 'live'}`),
    queryFn: ({ pageParam }) => readCards(filters, showArchived, pageParam),
    initialPageParam: filters.map(() => null) as SearchCursors,
    getNextPageParam: page => (page.next.some(cursor => cursor !== undefined) ? page.next : undefined),
    retry: false,
  })

  // A card both queries answer (or two pages answer) is one row.
  const seen = new Set<string>()
  const items = (list.data?.pages.flatMap(page => page.items) ?? []).filter(card => {
    if (seen.has(card.record_id)) return false
    seen.add(card.record_id)
    return true
  })
  const unitName = (id: string | null | undefined): string =>
    org.units.find(u => u.id === id)?.label ?? '—'
  const positionName = (id: string | null | undefined): string =>
    org.positions.find(p => p.id === id)?.label ?? '—'
  // A status the catalogue does not hold (a code the server may add) is shown as it is: the screen never shows
  // a missing message in place of a value.
  const statusText = (status: string | null | undefined): string => {
    const code = status ?? 'candidate'
    const id = `hr.card.status.${code}`
    return id in intl.messages ? t(id) : code
  }

  const status = (list.error as { status?: number } | null | undefined)?.status
  const forbidden = list.isError && (status === 401 || status === 403)
  const notFound = list.isError && status === 404
  // A search the server refuses (a filter that is not a valid value) has its own sentence; every other failure of
  // the list is the load error with the retry.
  const invalidFilter = list.isError && hrRefusal(list.error).reason === 'invalid_filter'
  // A caller without the HR permission gets the 403 of the request edge: the screen shows the refusal of the
  // platform (the same page every refused screen shows). The refusal is the only state of the OUTER boundary:
  // the list pane has a boundary of its own (below), so a search does not unmount the panel of the list — the
  // card that is open and the form of a new employee stay where they are (a half-typed employee and an unsaved
  // change of a card survive the search, and the panel does not open the first card again behind the officer's
  // back).
  const state = forbidden ? 'permission-denied' : 'success'

  function search(): void {
    setApplied(value.trim())
  }

  function clear(): void {
    setValue('')
    setApplied('')
  }

  /** A card of a row opens in the detail pane, and the route names it. */
  const open = (id: string): void => {
    setPicked(id)
    setCreating(false)
    navigate(`/admin/hr/employees/${id}`)
  }
  /** The detail pane closes: the route names the list alone. */
  const close = (): void => {
    setPicked(null)
    setCreating(false)
    navigate('/admin/hr/employees')
  }
  /** The new employee opens in the detail pane of the list. */
  const startNew = (): void => {
    setPicked(null)
    setCreating(true)
    navigate('/admin/hr/employees/new')
  }

  // A search that matched nobody is not an empty company: the screen says that the search found nothing and
  // offers to clear it.
  const filtered = applied !== ''

  const detail = creating ? (
    <HrEmployeeCreatePage onCancel={close} onDirtyChange={setFormDirty} />
  ) : picked != null ? (
    // The key is the card that is open: the pane of the card is remounted for the next card, so the edit of
    // one card never carries into the next one (the form of the card keeps its own state).
    <HrEmployeeCardPage
      key={picked}
      id={picked}
      initialTab={initialTab}
      initialDismissalType={initialDismissalType}
      onDirtyChange={setFormDirty}
    />
  ) : null

  return (
    <>
      <PageHeader
        eyebrow={t('hr.employees.eyebrow')}
        title={t('hr.employees.title')}
        lede={t('hr.employees.lede')}
        actions={
          <>
            {/* A caller the server refuses sees no print action and no document name (the rule of the
                register screen, its forbidden branch; REQ-938 criterion 9). */}
            {!forbidden && (
              <PrintAction
                label={t('hr.print.emptyCardForms')}
                testId="hr-employees-print-empty"
                documents={cardPrintDocuments(t, 'empty', printLanguages)}
                defaultLocale={uiLocale}
                errorId={printError ?? undefined}
                onError={err => setPrintError(printErrorId(err))}
              />
            )}
            <Button variant="primary" onClick={startNew} data-testid="hr-employees-new">
              {t('hr.employees.new')}
            </Button>
          </>
        }
      />
      <QueryStateBoundary state={state} onRetry={() => void list.refetch()}>
        <ListDetail
          screen="hr.employees"
          listLabel={t('hr.employees.listPane')}
          listDefault={55}
          listMin={360}
          defaultSelectId={items[0]?.record_id ?? null}
          // The first card of the list opens in the pane without changing the address (the order register of
          // the module does the same): the address names the card the reader opened.
          onDefaultSelect={id => {
            setPicked(id)
            setCreating(false)
          }}
          detailOpen={detail != null}
          onClose={close}
          // An unsaved form owns the Escape key: the pane stays open while the officer writes, so nothing he
          // typed is dropped by a key he pressed to leave a field.
          escapeCloses={!formDirty}
          empty={<p className="lf-hint">{t('hr.employees.card.empty')}</p>}
          tools={
            <div className="lf-toolbar">
              <Field
                label={t('hr.employees.search.value')}
                width="l"
                trailing={
                  value !== '' || filtered ? (
                    <Button
                      variant="ghost"
                      size="sm"
                      iconOnly
                      label={t('hr.employees.search.clear')}
                      icon={<X className="lf-icon" aria-hidden="true" />}
                      onClick={clear}
                      data-testid="hr-employees-clear"
                    />
                  ) : undefined
                }
              >
                <input
                  name="hr-employees-search-value"
                  value={value}
                  maxLength={200}
                  onChange={e => setValue(e.target.value)}
                  onKeyDown={e => {
                    if (e.key === 'Enter') search()
                  }}
                />
              </Field>
              <Checkbox
                label={t('hr.employees.showArchived')}
                checked={showArchived}
                onChange={setShowArchived}
                data-testid="hr-employees-show-archived"
              />
              <Button variant="secondary" size="sm" onClick={search} data-testid="hr-employees-search">
                {t('hr.employees.search.button')}
              </Button>
            </div>
          }
          list={
            <QueryStateBoundary state={list.isLoading ? 'loading' : 'success'} onRetry={() => void list.refetch()}>
              {notFound && <Banner tone="danger">{t('hr.employees.notFound')}</Banner>}
              {list.isError && !forbidden && !notFound && (
                <Banner
                  tone="danger"
                  action={
                    <Button variant="secondary" size="sm" onClick={() => void list.refetch()}>
                      {t('hr.employees.retry')}
                    </Button>
                  }
                >
                  {invalidFilter ? t('hr.employees.refusal.invalid_filter') : t('hr.employees.loadError')}
                </Banner>
              )}
              {/* The list stays on the screen while the rows that are loaded are there: a page that failed
                  behind them (the button "more") does not take the rows away (the list is a part of the
                  company, and the page that failed is named by the banner above). */}
              {(!list.isError || list.data) && (
                <DataTable
                  data={items}
                  getRowId={row => row.record_id}
                  // The current item of the list (SR-20): the row of the card that is open is marked
                  // (`is-selected` and `aria-current`), the way the tables of the other modules mark it.
                  // The mark follows the ROUTE: the address names the card the officer opened, so the mark
                  // moves with it and survives a reload of the list (a save, a search). The bare list and
                  // the route of a new employee name no card, so no row of them is marked.
                  selectedId={employeeId ?? null}
                  onRowClick={row => open(row.record_id)}
                  // Every row of the list carries the test id of its employee (the personnel number is unique
                  // in the company), so a run that looks for one employee of a company with many employees can
                  // name its row (the browser scenario of the card opens it that way).
                  rowProps={row => ({
                    'data-testid': `hr-employee-row-${row.personnel_number ?? row.record_id}`,
                  })}
                  emptyMessage={filtered ? t('hr.employees.noMatch.title') : t('hr.employees.empty.title')}
                  emptyText={
                    filtered ? t('hr.employees.noMatch.text', { value: applied }) : t('hr.employees.empty.text')
                  }
                  emptyAction={
                    filtered ? (
                      <Button variant="secondary" size="sm" onClick={clear} data-testid="hr-employees-no-match-clear">
                        {t('hr.employees.search.clear')}
                      </Button>
                    ) : undefined
                  }
                  columns={[
                    {
                      key: 'personnel_number',
                      label: t('hr.employees.column.personnelNumber'),
                      render: row => row.personnel_number ?? '—',
                      mono: true,
                    },
                    {
                      key: 'name',
                      label: t('hr.employees.column.name'),
                      render: row => fullName(row) || '—',
                    },
                    {
                      key: 'org_unit_id',
                      label: t('hr.employees.column.unit'),
                      render: row => unitName(row.org_unit_id),
                    },
                    {
                      key: 'position_id',
                      label: t('hr.employees.column.position'),
                      render: row => positionName(row.position_id),
                    },
                    {
                      key: 'status',
                      label: t('hr.employees.column.status'),
                      render: row => (
                        <StatusPill tone={row.archived ? 'neutral' : statusTone(row.status)}>
                          {row.archived ? t('hr.employees.archived') : statusText(row.status)}
                        </StatusPill>
                      ),
                    },
                  ]}
                />
              )}
            </QueryStateBoundary>
          }
          listFooter={
            <>
              {/* The read of the units and of the positions stopped at its bound: a row whose unit is behind
                  the bound is shown without a unit, so the screen says that the list is a part of the
                  company (owner checklist 15: a limit is shown, not hidden). */}
              {(org.unitsTruncated || org.positionsTruncated) && (
                <p className="lf-hint" data-testid="hr-employees-org-limited">
                  {t('hr.employees.options.truncated', { units: org.units.length, positions: org.positions.length })}
                </p>
              )}
              {/* The list of the server is a page: the officer reads the rest with the button under the list
                  (the page is named, so the limit is not hidden). */}
              {list.hasNextPage && (
                <div className="lf-btn-row">
                  <Button
                    variant="secondary"
                    size="sm"
                    onClick={() => void list.fetchNextPage()}
                    loading={list.isFetchingNextPage}
                    data-testid="hr-employees-more"
                  >
                    {t('hr.employees.list.more')}
                  </Button>
                  <span className="lf-hint">{t('hr.employees.list.shown', { shown: items.length })}</span>
                </div>
              )}
            </>
          }
          detail={detail}
        />
      </QueryStateBoundary>
    </>
  )
}

export default function HrEmployeesPage({
  employeeId,
  newEmployee,
  initialSearch,
  initialTab,
  initialDismissalType,
}: {
  employeeId?: string
  newEmployee?: boolean
  initialSearch?: string
  initialTab?: HrCardTab
  initialDismissalType?: DismissalType
} = {}) {
  return (
    <HrIntlProvider>
      <HrEmployeesInner
        employeeId={employeeId}
        newEmployee={newEmployee}
        initialSearch={initialSearch}
        initialTab={initialTab}
        initialDismissalType={initialDismissalType}
      />
    </HrIntlProvider>
  )
}
