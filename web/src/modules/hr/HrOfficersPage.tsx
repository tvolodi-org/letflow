/** HrOfficersPage — HR slice H1, build row W1 (design docs/bp/hr/h1-module-shell.md section 5; BP-HR-02).
 *
 *  The Chief HR Officer list of the tenant: the screen where the tenant administrator names the users who
 *  hold the HR permission. The list is a per-user list in the hr module's tenant row (backend row B2): the
 *  server answers `GET /api/v1/modules/hr/officers` with the user ids and replaces the whole list on `PUT`.
 *  A named officer may open the employee cards; nobody else sees them (the employee screens are the later
 *  rows W2 and W3).
 *
 *  The screen: the stored list, the picker that adds a user of this company, the reason every change is
 *  written to the audit log with, and the save that replaces the list whole. States: loading, load error with
 *  a retry, empty (nobody holds HR yet), the list, editing (a user picked, a reason written), saving, the
 *  refusal of the save and the saved list.
 *
 *  The names of the officers are read from the users of this company; when that read is refused the screen
 *  says why and names nobody new, so the list is never a wall of unreadable ids.
 */
import { useMemo, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { usersApi } from '@/api/identity'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DataTable } from '@/components/ui/DataTable'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { useToast } from '@/hooks/useToast'
import type { User } from '@/types/api'
import type { RendererState } from '@/utils/classifyError'
import { hrApi } from './hr.api'
import { HrIntlProvider } from './hrMessages'

/** How many users of the company the picker loads. A company with more has the rest in the users screen;
 *  the screen says so instead of hiding the limit. */
const USER_PAGE = 50

/** The refusal the server names in the problem detail (`invalid_officers`, `invalid_reason`, `user_not_found`). */
function refusalId(err: unknown): string {
  const e = err as { status?: number; details?: { detail?: string } } | null | undefined
  if (e?.status === 403) return 'hr.officers.refusal.forbidden'
  if (e?.status === 404) return 'hr.officers.refusal.user_not_found'
  const detail = e?.details?.detail
  if (detail === 'invalid_officers') return 'hr.officers.refusal.invalid_officers'
  if (detail === 'invalid_reason') return 'hr.officers.refusal.invalid_reason'
  if (detail === 'not_installed') return 'hr.officers.refusal.not_installed'
  return 'hr.officers.refusal.failed'
}

/** The same list in another order is the same list: the save is about the members, not their order. */
function sameList(a: string[], b: string[]): boolean {
  if (a.length !== b.length) return false
  const left = [...a].sort()
  const right = [...b].sort()
  return left.every((id, i) => id === right[i])
}

function HrOfficersInner() {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const keys = useTenantScopedQueryKeys()
  const queryClient = useQueryClient()

  const list = useQuery({
    queryKey: keys.hr.officers(),
    queryFn: () => hrApi.officers(),
    retry: false,
  })
  const users = useQuery({
    queryKey: keys.admin.users({ page_size: USER_PAGE }),
    queryFn: () => usersApi.list({ page_size: USER_PAGE }),
    retry: false,
  })

  const stored = useMemo(
    () => (Array.isArray(list.data?.officers) ? list.data.officers : []),
    [list.data],
  )
  const byId = useMemo(() => {
    const map = new Map<string, User>()
    for (const user of users.data?.items ?? []) map.set(user.id, user)
    return map
  }, [users.data])

  const [draft, setDraft] = useState<string[] | null>(null)
  const [reason, setReason] = useState('')
  const [picked, setPicked] = useState('')
  const current = draft ?? stored
  const changed = draft !== null && !sameList(draft, stored)

  const save = useMutation({
    mutationFn: () => hrApi.putOfficers(current, reason.trim()),
    onSuccess: () => {
      setDraft(null)
      setReason('')
      setPicked('')
      toast.success(t('hr.officers.saved'))
      void queryClient.invalidateQueries({ queryKey: keys.hr.officers() })
    },
  })

  const addable = (users.data?.items ?? []).filter((user) => !current.includes(user.id))
  const reasonMissing = reason.trim() === ''
  const saveDisabled = !changed || reasonMissing

  /** The rows of the table: the name of the person when the users of the company could be read, the id otherwise. */
  const rows = current.map((id) => {
    const user = byId.get(id)
    return {
      id,
      name: user ? user.display_name || user.email : id,
      email: user ? user.email : t('hr.officers.unknownUser'),
    }
  })

  function add(): void {
    if (picked === '') return
    setDraft(current.includes(picked) ? current : [...current, picked])
    setPicked('')
  }

  function remove(id: string): void {
    setDraft(current.filter((other) => other !== id))
  }

  // A 404 is the module not being installed in this company: the screen says so instead of a load error.
  const listStatus = (list.error as { status?: number } | null | undefined)?.status
  const notInstalled = list.isError && listStatus === 404
  const forbidden = list.isError && (listStatus === 401 || listStatus === 403)
  const state: RendererState = list.isLoading ? 'loading' : forbidden ? 'permission-denied' : 'success'

  return (
    <>
      <PageHeader
        eyebrow={t('hr.eyebrow')}
        title={t('hr.officers.title')}
        lede={t('hr.officers.lede')}
        actions={
          <Button
            variant="primary"
            onClick={() => save.mutate()}
            loading={save.isPending}
            disabled={saveDisabled || notInstalled}
            data-testid="hr-officers-save"
          >
            {t('hr.officers.save')}
          </Button>
        }
      />
      <QueryStateBoundary state={state} onRetry={() => void list.refetch()}>
        {notInstalled && <Banner tone="info">{t('hr.officers.notInstalled')}</Banner>}
        {list.isError && !notInstalled && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void list.refetch()}>
                {t('hr.officers.retry')}
              </Button>
            }
          >
            {t('hr.officers.loadError')}
          </Banner>
        )}
        {save.isError && <Banner tone="danger">{t(refusalId(save.error))}</Banner>}

        {!list.isError && (
          <section className="lf-card" aria-labelledby="hr-officers-list-title">
            <div className="lf-card__head">
              <h3 className="lf-card__title" id="hr-officers-list-title">
                {t('hr.officers.listTitle')}
              </h3>
            </div>
            <div className="lf-card__body lf-form">
              <DataTable
                data={rows}
                getRowId={(row) => row.id}
                emptyMessage={t('hr.officers.empty.title')}
                emptyText={t('hr.officers.empty.text')}
                columns={[
                  { key: 'name', label: t('hr.officers.column.name'), render: (row) => row.name },
                  { key: 'email', label: t('hr.officers.column.email'), render: (row) => row.email },
                  {
                    key: 'actions',
                    label: '',
                    align: 'end',
                    render: (row) => (
                      <Button
                        variant="ghost"
                        size="sm"
                        onClick={() => remove(row.id)}
                        data-testid={`hr-officers-remove-${row.id}`}
                      >
                        {t('hr.officers.remove')}
                      </Button>
                    ),
                  },
                ]}
              />
            </div>
          </section>
        )}

        {!list.isError && (
          <section className="lf-card" aria-labelledby="hr-officers-add-title">
            <div className="lf-card__head">
              <h3 className="lf-card__title" id="hr-officers-add-title">
                {t('hr.officers.add.title')}
              </h3>
            </div>
            <div className="lf-card__body lf-form">
              {users.isError ? (
                <Banner tone="warning">{t('hr.officers.usersUnavailable')}</Banner>
              ) : (
                <>
                  {users.data?.next_cursor && (
                    <TruncatedNotice messageId="hr.officers.usersTruncated" count={USER_PAGE} />
                  )}
                  <Select
                    name="hr-officer-user"
                    label={t('hr.officers.field.user')}
                    value={picked}
                    // The picker names a user by the address the company knows them by; the table of the
                    // officers above shows the name of the person. An address is unique, a display name is not.
                    options={addable.map((user) => ({ value: user.id, label: user.email }))}
                    placeholder={t('hr.officers.choose')}
                    onChange={setPicked}
                    width="m"
                  />
                  <div className="lf-btn-row">
                    <Button
                      variant="secondary"
                      size="sm"
                      onClick={add}
                      disabled={picked === ''}
                      data-testid="hr-officers-add"
                    >
                      {t('hr.officers.add')}
                    </Button>
                  </div>
                </>
              )}
              <Field
                label={t('hr.officers.field.reason')}
                hint={reasonMissing ? t('hr.officers.hint.reason') : undefined}
                width="m"
              >
                <input
                  id="hr-officer-reason"
                  name="reason"
                  value={reason}
                  maxLength={500}
                  onChange={(e) => setReason(e.target.value)}
                />
              </Field>
              {!changed && <p className="lf-hint">{t('hr.officers.hint.unchanged')}</p>}
            </div>
          </section>
        )}
      </QueryStateBoundary>
    </>
  )
}

export default function HrOfficersPage() {
  return (
    <HrIntlProvider>
      <HrOfficersInner />
    </HrIntlProvider>
  )
}
