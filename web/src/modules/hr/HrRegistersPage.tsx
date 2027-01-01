/** HrRegistersPage — the two registers of the hiring (HR slice H3, build row B10; design
 *  `docs/bp/hr/h3-hiring.md` 4 and 7; BP-HR-34): the contract register and the assignment register.
 *
 *  A register is a TABLE of rows, not a list with a record beside it: a row of the contract register
 *  is a number, a date, an employee, a kind and a state, and a row of the assignment register is an
 *  employee, a unit, a position and two dates. Neither row is a record that is written (the rows are
 *  written by the approve event of their document), so the screen keeps the grid of the design system
 *  and opens no pane of its own.
 *
 *  The two registers live under two addresses (`/admin/hr/registers/contracts` and
 *  `/admin/hr/registers/assignments`), and both render THIS element: the address says which register
 *  is open, and the tab moves between them. The filter is the period (`from`, `to`): the date fields
 *  of the design system, an empty field means no bound.
 *
 *  The register never shows an IIN or a document number (the personal data of the card stays on the
 *  card). Invented people only in the fixture of the shots (D-261).
 */
import { useState } from 'react'
import { useQuery, keepPreviousData } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useHrQueryKeys } from './hrQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { DateField } from '@/components/ui/DateField'
import { FilterBar } from '@/components/ui/FilterBar'
import { usePhoneLayout } from '@/components/ui/layout/usePhoneLayout'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { Tabs } from '@/components/ui/Tabs'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import {
  hrApi,
  type HrAssignmentRegisterRow,
  type HrContractRegisterRow,
} from './hr.api'
import { HrIntlProvider } from './hrMessages'
import { formatDate } from '@/i18n/format'

/** The two registers of the screen; the tab of each one. */
export type HrRegisterTab = 'contracts' | 'assignments'

/** The cap of the server's list; the notice says it when more rows exist. */
const LIST_CAP = 500

/** The tone of the pill of a state of the contract register (`valid`, `ended`). */
const TONES: Record<string, StatusTone> = {
  valid: 'success',
  ended: 'neutral',
}

function HrRegistersInner({ tab }: { tab: HrRegisterTab }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useHrQueryKeys()
  const navigate = useNavigate()
  const [from, setFrom] = useState('')
  const [to, setTo] = useState('')
  const phone = usePhoneLayout()
  const clearPeriod = (): void => {
    setFrom('')
    setTo('')
  }

  // The two registers are two reads: the tab says which one is read, and the other one waits. The
  // rows of the register that was open stay on the screen while the next one is read (the filters
  // of the screen do not disappear under the reader when the tab changes).
  const contracts = useQuery({
    queryKey: keys.registers('contracts', from, to),
    queryFn: () => hrApi.contractRegister({ from: from || undefined, to: to || undefined }),
    enabled: tab === 'contracts',
    placeholderData: keepPreviousData,
    retry: false,
  })

  const assignments = useQuery({
    queryKey: keys.registers('assignments', from, to),
    queryFn: () => hrApi.assignmentRegister({ from: from || undefined, to: to || undefined }),
    enabled: tab === 'assignments',
    placeholderData: keepPreviousData,
    retry: false,
  })

  const list = tab === 'contracts' ? contracts : assignments
  const status = (list.error as { status?: number } | null | undefined)?.status
  const forbidden = list.isError && (status === 401 || status === 403)

  const changeTab = (next: string): void => {
    navigate(`/admin/hr/registers/${next}`)
  }

  return (
    <>
      <PageHeader
        eyebrow={t('hr.registers.eyebrow')}
        title={t('hr.registers.title')}
        lede={t('hr.registers.lede')}
        primary={null}
      />
      <QueryStateBoundary state={forbidden ? 'permission-denied' : 'success'}>
        <section className="lf-card" aria-labelledby="hr-registers-title">
          <div className="lf-card__head">
            <h3 className="lf-card__title" id="hr-registers-title">
              {t('hr.registers.listTitle')}
            </h3>
            <Tabs
              idPrefix="hr-registers"
              items={[
                { id: 'contracts', label: t('hr.registers.tab.contracts') },
                { id: 'assignments', label: t('hr.registers.tab.assignments') },
              ]}
              selected={tab}
              onChange={changeTab}
            />
          </div>
          <div className="lf-card__body">
            {/* On a phone the period stands behind one button (platform rule 29c), which clears it too. */}
            <FilterBar
              {...(phone ? { activeCount: [from, to].filter((v) => v !== '').length, onClear: clearPeriod } : {})}
            >
              <DateField
                label={t('hr.registers.filter.from')}
                value={from}
                onChange={setFrom}
                optional
                data-testid="hr-registers-filter-from"
              />
              <DateField
                label={t('hr.registers.filter.to')}
                value={to}
                onChange={setTo}
                optional
                data-testid="hr-registers-filter-to"
              />
              {!phone && (from !== '' || to !== '') && (
                <Button
                  variant="ghost"
                  size="sm"
                  onClick={clearPeriod}
                  data-testid="hr-registers-filter-clear"
                >
                  {t('hr.registers.filter.clear')}
                </Button>
              )}
            </FilterBar>
            <QueryStateBoundary
              state={list.isLoading ? 'loading' : 'success'}
              onRetry={() => void list.refetch()}
            >
              {list.isError ? (
                <Banner
                  tone="danger"
                  action={
                    <Button variant="secondary" size="sm" onClick={() => void list.refetch()}>
                      {t('hr.registers.retry')}
                    </Button>
                  }
                >
                  {t('hr.registers.loadError')}
                </Banner>
              ) : tab === 'contracts' ? (
                <DataTable<HrContractRegisterRow>
                  data={contracts.data?.items ?? []}
                  getRowId={(row) => row.record_id}
                  emptyMessage={t('hr.registers.empty.title')}
                  emptyText={t('hr.registers.empty.text')}
                  tableProps={{ 'data-testid': 'hr-registers-contracts' }}
                  columns={[
                    {
                      key: 'number',
                      label: t('hr.registers.column.number'),
                      mono: true,
                      render: (row) => row.number,
                    },
                    {
                      key: 'contract_date',
                      label: t('hr.registers.column.date'),
                      mono: true,
                      render: (row) => formatDate(row.contract_date, undefined, intl.locale) || '—',
                    },
                    {
                      key: 'employee',
                      label: t('hr.registers.column.employee'),
                      render: (row) => row.employee,
                    },
                    {
                      key: 'kind',
                      label: t('hr.registers.column.kind'),
                      render: (row) => t(`hr.registers.kind.${row.kind}`),
                    },
                    {
                      key: 'start_date',
                      label: t('hr.registers.column.start'),
                      mono: true,
                      render: (row) => formatDate(row.start_date, undefined, intl.locale) || '—',
                    },
                    {
                      key: 'end_date',
                      label: t('hr.registers.column.end'),
                      mono: true,
                      render: (row) => formatDate(row.end_date, undefined, intl.locale) || '—',
                    },
                    {
                      key: 'state',
                      label: t('hr.registers.column.state'),
                      render: (row) => (
                        <StatusPill tone={TONES[row.state] ?? 'neutral'}>{t(`hr.registers.state.${row.state}`)}</StatusPill>
                      ),
                    },
                  ]}
                />
              ) : (
                <DataTable<HrAssignmentRegisterRow>
                  data={assignments.data?.items ?? []}
                  getRowId={(row) => row.record_id}
                  emptyMessage={t('hr.registers.empty.title')}
                  emptyText={t('hr.registers.empty.text')}
                  tableProps={{ 'data-testid': 'hr-registers-assignments' }}
                  columns={[
                    {
                      key: 'employee',
                      label: t('hr.registers.column.employee'),
                      render: (row) => row.employee,
                    },
                    {
                      key: 'unit',
                      label: t('hr.registers.column.unit'),
                      render: (row) => row.unit,
                    },
                    {
                      key: 'position',
                      label: t('hr.registers.column.position'),
                      render: (row) => row.position,
                    },
                    {
                      key: 'from_date',
                      label: t('hr.registers.column.start'),
                      mono: true,
                      render: (row) => formatDate(row.from_date, undefined, intl.locale) || '—',
                    },
                    {
                      key: 'to_date',
                      label: t('hr.registers.column.end'),
                      mono: true,
                      render: (row) => formatDate(row.to_date, undefined, intl.locale) || '—',
                    },
                  ]}
                />
              )}
            </QueryStateBoundary>
            {list.data?.truncated === true && (
              <TruncatedNotice messageId="hr.registers.truncated" count={LIST_CAP} />
            )}
          </div>
        </section>
      </QueryStateBoundary>
    </>
  )
}

export default function HrRegistersPage(props: { tab: HrRegisterTab }) {
  return (
    <HrIntlProvider>
      <HrRegistersInner {...props} />
    </HrIntlProvider>
  )
}
