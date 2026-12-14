/** HrEmployeesPage — the employee cards of the company (HR slice H1, build row W2; BP-HR-03).
 *
 *  The list of the Chief HR Officer: the cards of this company, an exact search by the personnel number, the
 *  surname or the IIN, and the way to a new employee. The rows show readable values (the personnel number, the
 *  name, the unit and the position by name), never a raw id.
 *
 *  The permission of the list is `HrAccess`, which the Chief HR Officer list grants at the request edge
 *  (`Letflow.Api.HrOfficers`). A caller without it gets the same 404 as for an unknown card (INV-5): the screen
 *  says the card does not exist and shows nothing of the company.
 *
 *  Invented people only (D-261): the screen carries no name of a real person. */
import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link, useNavigate } from 'react-router-dom'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { StatusPill, type StatusTone } from '@/components/ui/StatusPill'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { hrEmployeesApi, hrRefusal, type HrCard } from './hrEmployees.api'
import { HrIntlProvider } from './hrMessages'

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

/** The search of the list: the field to match and the value to match. */
export interface HrEmployeeSearch {
  by: 'code' | 'surname' | 'iin'
  value: string
}

function HrEmployeesInner({ initialSearch }: { initialSearch?: HrEmployeeSearch }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const keys = useTenantScopedQueryKeys()
  const navigate = useNavigate()
  const org = useHrOrgOptions()

  const [by, setBy] = useState<HrEmployeeSearch['by']>(initialSearch?.by ?? 'code')
  const [value, setValue] = useState(initialSearch?.value ?? '')
  const [applied, setApplied] = useState<HrEmployeeSearch>(initialSearch ?? { by: 'code', value: '' })

  const filter = applied.value === '' ? {} : { [applied.by]: applied.value }
  const list = useQuery({
    queryKey: keys.hr.employees(`${applied.by}:${applied.value}`),
    queryFn: () => hrEmployeesApi.list(filter),
    retry: false,
  })

  const items = list.data?.items ?? []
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
  // platform (the same page every refused screen shows).
  const state = list.isLoading ? 'loading' : forbidden ? 'permission-denied' : 'success'

  function search(): void {
    setApplied({ by, value: value.trim() })
  }

  function clear(): void {
    setValue('')
    setApplied({ by, value: '' })
  }

  // A search that matched nobody is not an empty company: the screen says that the search found nothing and
  // offers to clear it.
  const filtered = applied.value !== ''

  return (
    <>
      <PageHeader
        eyebrow={t('hr.employees.eyebrow')}
        title={t('hr.employees.title')}
        lede={t('hr.employees.lede')}
        actions={
          <Link
            to="/admin/hr/employees/new"
            className="lf-btn lf-btn--primary"
            data-testid="hr-employees-new"
          >
            {t('hr.employees.new')}
          </Link>
        }
      />
      <QueryStateBoundary state={state} onRetry={() => void list.refetch()}>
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

        {!list.isError && (
          <>
            <section className="lf-card" aria-labelledby="hr-employees-search-title">
              <div className="lf-card__head">
                <h3 className="lf-card__title" id="hr-employees-search-title">
                  {t('hr.employees.searchTitle')}
                </h3>
              </div>
              <div className="lf-card__body lf-form">
                <Select
                  name="hr-employees-search-by"
                  label={t('hr.employees.search.by')}
                  value={by}
                  options={[
                    { value: 'code', label: t('hr.employees.search.personnelNumber') },
                    { value: 'surname', label: t('hr.employees.search.surname') },
                    { value: 'iin', label: t('hr.employees.search.iin') },
                  ]}
                  onChange={v => setBy(v as 'code' | 'surname' | 'iin')}
                  width="m"
                />
                <Field label={t('hr.employees.search.value')} width="m">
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
                <div className="lf-btn-row">
                  <Button variant="primary" size="sm" onClick={search} data-testid="hr-employees-search">
                    {t('hr.employees.search.button')}
                  </Button>
                  <Button variant="ghost" size="sm" onClick={clear} data-testid="hr-employees-clear">
                    {t('hr.employees.search.clear')}
                  </Button>
                </div>
              </div>
            </section>

            <section className="lf-card" aria-labelledby="hr-employees-list-title">
              <div className="lf-card__head">
                <h3 className="lf-card__title" id="hr-employees-list-title">
                  {t('hr.employees.listTitle')}
                </h3>
              </div>
              <div className="lf-card__body">
                <DataTable
                  data={items}
                  getRowId={row => row.record_id}
                  onRowClick={row => navigate(`/admin/hr/employees/${row.record_id}`)}
                  emptyMessage={filtered ? t('hr.employees.noMatch.title') : t('hr.employees.empty.title')}
                  emptyText={
                    filtered ? t('hr.employees.noMatch.text', { value: applied.value }) : t('hr.employees.empty.text')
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
                        <StatusPill tone={statusTone(row.status)}>
                          {statusText(row.status)}
                        </StatusPill>
                      ),
                    },
                  ]}
                />
                {/* The read of the units and of the positions stopped at its bound: a row whose unit is behind
                    the bound is shown without a unit, so the screen says that the list is a part of the
                    company (owner checklist 15: a limit is shown, not hidden). */}
                {(org.unitsTruncated || org.positionsTruncated) && (
                  <p className="lf-hint" data-testid="hr-employees-org-limited">
                    {t('hr.employees.options.truncated', { units: org.units.length, positions: org.positions.length })}
                  </p>
                )}
              </div>
            </section>
          </>
        )}
      </QueryStateBoundary>
    </>
  )
}

export default function HrEmployeesPage({ initialSearch }: { initialSearch?: HrEmployeeSearch } = {}) {
  return (
    <HrIntlProvider>
      <HrEmployeesInner initialSearch={initialSearch} />
    </HrIntlProvider>
  )
}
