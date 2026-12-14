/** HrEmployeeCardPage — the card of one employee (HR slice H1, build row W2; BP-HR-03).
 *
 *  The card of the Chief HR Officer: the personal sheet of the employee, the change of it, and the change log
 *  (who, when, field, old value, new value). The change log is the record's own event history, served by the
 *  HR route to the HR role only (design `docs/bp/hr/h1-module-shell.md` section 4.3).
 *
 *  A dismissed card is read-only (design 4.2, В9: no erase function; the data stays). A caller without the HR
 *  permission gets the same 404 as for an unknown card (INV-5): the screen says the card does not exist and
 *  shows nothing of it.
 *
 *  Invented people only (D-261). */
import { Fragment, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { Link, useParams } from 'react-router-dom'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Tabs } from '@/components/ui/Tabs'
import { useToast } from '@/hooks/useToast'
import { useHrOrgOptions } from '@/hooks/useHrOrgOptions'
import { formatDateTime } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import HrEmployeeForm, { HR_CARD_FIELDS, type HrEmployeeValues, type HrFieldSpec } from './HrEmployeeForm'
import { hrEmployeesApi, hrFieldRefusalId, hrRefusal, hrRefusalId, type HrCard } from './hrEmployees.api'
import { HrIntlProvider } from './hrMessages'

/** The raw value of a card field: what the change form fills its fields with. */
function rawValue(card: HrCard, key: string): string | boolean {
  const value = (card as unknown as Record<string, unknown>)[key]
  if (value === undefined || value === null || value === '') return ''
  if (typeof value === 'boolean') return value
  return String(value)
}

/** The value of the change log as the officer reads it: a scalar as its text, a value with a shape as its
 *  JSON. A value that is neither is never "[object Object]" (the text of `String/1` on an object). */
function historyValue(value: unknown): string {
  if (value === null || value === undefined) return '—'
  if (typeof value === 'string') return value
  if (typeof value === 'number' || typeof value === 'boolean') return String(value)
  try {
    return JSON.stringify(value) ?? '—'
  } catch {
    return '—'
  }
}

function HrEmployeeCardInner({ initialTab = 'card' }: { initialTab?: 'card' | 'history' }) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const locale = useUiLocale()
  const org = useHrOrgOptions()
  const keys = useTenantScopedQueryKeys()
  const queryClient = useQueryClient()
  const { id = '' } = useParams()

  const [tab, setTab] = useState<string>(initialTab)
  const [editing, setEditing] = useState(false)
  const [values, setValues] = useState<HrEmployeeValues>({})

  const card = useQuery({
    queryKey: keys.hr.employee(id),
    queryFn: () => hrEmployeesApi.read(id),
    enabled: id !== '',
    retry: false,
  })
  const history = useQuery({
    queryKey: keys.hr.employeeHistory(id),
    queryFn: () => hrEmployeesApi.history(id),
    enabled: tab === 'history' && id !== '',
    retry: false,
  })

  const save = useMutation({
    mutationFn: (attrs: Record<string, unknown>) => hrEmployeesApi.update(id, attrs),
    onSuccess: answer => {
      toast.success(t('hr.employees.card.saved'))
      // The answer of a change carries the same warning of the same full name as the answer of a create
      // (A-31): it is a warning, not a refusal.
      if ((answer.warnings ?? []).includes('same_full_name')) {
        toast.warning(t('hr.employees.warning.sameFullName'))
      }
      setEditing(false)
      void queryClient.invalidateQueries({ queryKey: keys.hr.employee(id) })
      void queryClient.invalidateQueries({ queryKey: keys.hr.employeeHistory(id) })
    },
  })

  function startEditing(): void {
    const current = card.data
    const next: HrEmployeeValues = {}
    for (const field of HR_CARD_FIELDS) {
      next[field.key] = rawValue(current ?? ({} as HrCard), field.key)
    }
    setValues(next)
    setEditing(true)
  }

  function change(key: string, value: string | boolean): void {
    setValues(prev => ({ ...prev, [key]: value }))
  }

  function submit(): void {
    const attrs: Record<string, unknown> = {}
    for (const [key, value] of Object.entries(values)) {
      if (value === '' || value === undefined || value === null) continue
      attrs[key] = value
    }
    save.mutate(attrs)
  }

  const refusal = hrRefusal(save.error)
  const fieldError = refusal.field ? { key: refusal.field, text: t(hrFieldRefusalId(save.error)) } : null
  const current = card.data
  const dismissed = current?.status === 'dismissed'
  const status = (card.error as { status?: number } | null | undefined)?.status
  // A card the caller may not see answers the same 404 as an unknown card (INV-5): the screen says that the
  // card does not exist and shows nothing of it.
  const notFound = card.isError && (status === 404 || status === 403)
  const state = card.isLoading ? 'loading' : 'success'

  // A value the catalogue does not hold (an enum code the server may add) is shown as it is: the screen never
  // shows a missing message in place of a value.
  const known = (id: string): boolean => id in intl.messages
  const text = (id: string, fallback: string): string => (known(id) ? t(id) : fallback)

  /** The value of a card field as the screen shows it: the flags and the enum codes are the texts of the
   *  catalogue in the language of the screen, never the code of the server. */
  const displayValue = (card: HrCard, field: HrFieldSpec): string => {
    const value = rawValue(card, field.key)
    if (value === '') return ''
    if (field.kind === 'bool') return text(`hr.card.flag.${value ? 'yes' : 'no'}`, value ? 'yes' : 'no')
    if (field.kind === 'gender') return text(`hr.card.gender.${value}`, String(value))
    if (field.kind === 'status') return text(`hr.card.status.${value}`, String(value))
    return String(value)
  }

  const rows: [string, string, boolean][] = current
    ? [
        [t('hr.employees.column.personnelNumber'), current.personnel_number ?? '', true],
        [t('hr.card.field.org_unit_id'), org.units.find(u => u.id === current.org_unit_id)?.label ?? '', false],
        [t('hr.card.field.position_id'), org.positions.find(p => p.id === current.position_id)?.label ?? '', false],
        ...HR_CARD_FIELDS.map(field => [
          t(`hr.card.field.${field.key}`),
          displayValue(current, field),
          field.mono === true,
        ] as [string, string, boolean]),
      ]
    : []

  return (
    <>
      <PageHeader
        eyebrow={t('hr.employees.eyebrow')}
        title={t('hr.employees.card.title')}
        lede={current ? [current.surname, current.name, current.patronymic].filter(Boolean).join(' ') : ''}
        actions={
          <>
            <Link to="/admin/hr/employees" className="lf-btn lf-btn--ghost">
              {t('hr.employees.listTitle')}
            </Link>
            {current && !dismissed && !editing && (
              <Button variant="primary" onClick={startEditing} data-testid="hr-employee-card-edit">
                {t('hr.employees.card.edit')}
              </Button>
            )}
          </>
        }
      />
      <QueryStateBoundary state={state} onRetry={() => void card.refetch()}>
        {notFound && <Banner tone="danger">{t('hr.employees.notFound')}</Banner>}
        {card.isError && !notFound && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void card.refetch()}>
                {t('hr.employees.retry')}
              </Button>
            }
          >
            {t('hr.employees.loadError')}
          </Banner>
        )}

        {current && (
          <>
            {dismissed && <Banner tone="info">{t('hr.employees.card.readOnly')}</Banner>}
            {save.isError && !refusal.field && (
              <Banner tone="danger">{t(hrRefusalId(save.error))}</Banner>
            )}
            {/* The read of the units and of the positions stopped at its bound: the card names its unit from
                that list, so the screen says that the list is a part of the company (owner checklist 15). */}
            {(org.unitsTruncated || org.positionsTruncated) && (
              <p className="lf-hint" data-testid="hr-employee-card-org-limited">
                {t('hr.employees.options.truncated', { units: org.units.length, positions: org.positions.length })}
              </p>
            )}

            <Tabs
              items={[
                { id: 'card', label: t('hr.employees.card.tab') },
                { id: 'history', label: t('hr.employees.card.historyTab') },
              ]}
              selected={tab}
              onChange={setTab}
              idPrefix="hr-employee"
            />

            {tab === 'card' && (
              <section className="lf-card" aria-labelledby="hr-employee-card-title">
                <div className="lf-card__head">
                  <h3 className="lf-card__title" id="hr-employee-card-title">
                    {t('hr.employees.card.title')}
                  </h3>
                </div>
                <div className="lf-card__body">
                  {editing ? (
                    <>
                      <HrEmployeeForm
                        values={values}
                        onChange={change}
                        fieldError={fieldError}
                        disabled={save.isPending}
                      />
                      <div className="lf-btn-row">
                        <Button
                          variant="primary"
                          onClick={submit}
                          loading={save.isPending}
                          data-testid="hr-employee-card-save"
                        >
                          {t('hr.employees.card.save')}
                        </Button>
                        <Button variant="ghost" onClick={() => setEditing(false)}>
                          {t('hr.employees.card.cancel')}
                        </Button>
                      </div>
                    </>
                  ) : (
                    <dl className="lf-dl" data-testid="hr-employee-card-facts">
                      {rows.map(([label, value, mono]) => (
                        <Fragment key={label}>
                          <dt>{label}</dt>
                          <dd className={mono ? 'mono' : undefined}>{value === '' ? '—' : value}</dd>
                        </Fragment>
                      ))}
                    </dl>
                  )}
                </div>
              </section>
            )}

            {tab === 'history' && (
              <section className="lf-card" aria-labelledby="hr-employee-history-title">
                <div className="lf-card__head">
                  <h3 className="lf-card__title" id="hr-employee-history-title">
                    {t('hr.employees.card.historyTab')}
                  </h3>
                </div>
                <div className="lf-card__body">
                  <DataTable
                    data={(history.data?.items ?? []).map((row, index) => ({ ...row, key: `${index}` }))}
                    getRowId={row => row.key}
                    emptyMessage={t('hr.employees.history.empty')}
                    columns={[
                      {
                        key: 'actor_display_name',
                        label: t('hr.employees.history.actor'),
                        render: row => row.actor_display_name ?? '—',
                      },
                      {
                        key: 'changed_at',
                        label: t('hr.employees.history.when'),
                        render: row => formatDateTime(row.changed_at ?? null, undefined, locale),
                      },
                      {
                        key: 'field',
                        label: t('hr.employees.history.field'),
                        render: row => {
                          const id = `hr.card.field.${row.field}`
                          // A field the catalogue does not hold keeps its key: a raw key in the mono style, never a
                          // missing message.
                          return known(id) ? t(id) : <span className="mono">{row.field}</span>
                        },
                      },
                      {
                        key: 'old_value',
                        label: t('hr.employees.history.oldValue'),
                        render: row => historyValue(row.old_value),
                      },
                      {
                        key: 'new_value',
                        label: t('hr.employees.history.newValue'),
                        render: row => historyValue(row.new_value),
                      },
                    ]}
                  />
                  {history.data?.truncated && <p className="lf-hint">{t('hr.employees.history.truncated')}</p>}
                </div>
              </section>
            )}
          </>
        )}
      </QueryStateBoundary>
    </>
  )
}

/** The card of an employee (HR slice H1, build row W2). `initialTab` opens the screen on a tab; the route
 *  leaves it on the card, the harness fixture of the change log opens it on the history. */
export default function HrEmployeeCardPage({ initialTab }: { initialTab?: 'card' | 'history' } = {}) {
  return (
    <HrIntlProvider>
      <HrEmployeeCardInner initialTab={initialTab} />
    </HrIntlProvider>
  )
}
