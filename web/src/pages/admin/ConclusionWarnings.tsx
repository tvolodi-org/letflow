/** ConclusionWarnings — T-4605 (slice S8 of `docs/bp/stock/conclusions.md` section 6). Sets the two
 *  tenant settings of the stock conclusion warning: how many days before the end of a customs
 *  conclusion the warning goes out (30 when the company set none) and which users of the company
 *  are warned (an empty list = nobody). Saved through `PATCH /api/v1/tenant/settings`; the server
 *  enforces the permission and validates the values again, and its message is shown in the card.
 *
 *  Shown by AppearanceSettingsPage to holders of `TenantSettingsManage`. The user list comes from
 *  the platform's own `GET /api/v1/identity/users` (held by the tenant administrator), so the
 *  recipients are users of THIS company and never a free e-mail address.
 *
 *  A chosen user that is not on the loaded page (the search hid it, or the company has more than
 *  one page of users) is named by its OWN RECORD — the name and the e-mail of the user, read
 *  through `GET /api/v1/identity/users/:id`, the same `:UsersManage` route and the same tenant
 *  schema as the list — and never by its id (owner checklist item 5: "never raw UUIDs"). */
import { useState } from 'react'
import { useMutation, useQueries, useQueryClient } from '@tanstack/react-query'
import { usersApi } from '@/api/identity'
import { tenantSettingsApi } from '@/api/tenantSettings'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useAdminUsers } from '@/hooks/useAdminUsers'
import { useTenantSettings } from '@/hooks/useTenantSettings'
import { useToast } from '@/hooks/useToast'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { Field } from '@/components/ui/Field'
import { FetchError } from '@/components/ui/FetchError'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { Skeleton } from '@/components/ui/Skeleton'
import { apiErrorText } from '@/pages/me/MySettingsPage'
import { conclusionWarningsMessages } from './conclusionWarningsMessages'

const DAYS_MIN = 1
const DAYS_MAX = 365
const RECIPIENTS_MAX = 20
const USER_PAGE_SIZE = 100
const USER_DETAIL_STALE_MS = 5 * 60_000

export function ConclusionWarnings() {
  const m = conclusionWarningsMessages[useUiLocale()]
  const toast = useToast()
  const qc = useQueryClient()
  const keys = useTenantScopedQueryKeys().me
  const adminKeys = useTenantScopedQueryKeys().admin
  const settings = useTenantSettings()

  const [days, setDays] = useState<string | null>(null)
  const [recipients, setRecipients] = useState<string[] | null>(null)
  const [term, setTerm] = useState('')
  const [query, setQuery] = useState('')
  const [error, setError] = useState<string | null>(null)

  const users = useAdminUsers({ search: query, status: 'active', page_size: USER_PAGE_SIZE })

  const save = useMutation({
    mutationFn: (body: { 'stock.conclusion_warning_days': number; 'stock.conclusion_warning_user_ids': string[] }) =>
      tenantSettingsApi.patchConclusionWarnings(body),
    onSuccess: async () => {
      setError(null)
      setDays(null)
      setRecipients(null)
      await qc.invalidateQueries({ queryKey: keys.tenantSettings() })
      toast.success(m.saved)
    },
    onError: (err) => setError(apiErrorText(err, m.saveError)),
  })

  const currentDays = settings.data?.['stock.conclusion_warning_days'] ?? 30
  const currentRecipients = settings.data?.['stock.conclusion_warning_user_ids'] ?? []
  const daysValue = days ?? String(currentDays)
  const daysNumber = Number(daysValue)
  const daysInvalid = !Number.isInteger(daysNumber) || daysNumber < DAYS_MIN || daysNumber > DAYS_MAX
  const chosen = recipients ?? currentRecipients
  const dirty = (days !== null && daysNumber !== currentDays) || (recipients !== null && !sameIds(chosen, currentRecipients))
  const canSave = dirty && !daysInvalid && chosen.length <= RECIPIENTS_MAX

  const loaded = users.data?.items ?? []
  const listed = new Set(loaded.map(u => u.id))
  const offPage = chosen.filter(id => !listed.has(id))

  // The record of every chosen user that the loaded page does not show: the name and the e-mail
  // of the user, read one by one. The read is the platform's own user route, so it answers for the
  // tenant of the caller only, and a user of another tenant is simply not found.
  const offPageRecords = useQueries({
    queries: offPage.map(id => ({
      queryKey: adminKeys.userDetail(id),
      queryFn: () => usersApi.get(id),
      retry: false,
      staleTime: USER_DETAIL_STALE_MS,
    })),
  })

  function toggle(id: string, checked: boolean) {
    const next = checked ? [...chosen, id] : chosen.filter(x => x !== id)
    setRecipients(next)
  }

  return (
    <div data-testid="conclusion-warnings">
      <FormSection title={m.sectionTitle}>
        {settings.isPending ? (
          <div aria-busy="true" aria-label={m.loading}>
            <Skeleton width="60%" />
          </div>
        ) : settings.isError ? (
          <FetchError onRetry={() => void settings.refetch()} />
        ) : (
          <>
            <p className="lf-hint">{m.lede}</p>
            {error && <Banner tone="danger">{error}</Banner>}
            <Field
              label={m.daysLabel}
              error={days !== null && daysInvalid ? m.daysError : undefined}
              width="s"
            >
              <input
                type="number"
                min={DAYS_MIN}
                max={DAYS_MAX}
                value={daysValue}
                data-testid="conclusion-warning-days"
                onChange={e => setDays(e.target.value)}
              />
            </Field>
            <Field label={m.recipientsLabel} hint={m.recipientsHint} group>
              <div data-testid="conclusion-warning-recipients">
                {users.isPending ? (
                  <div aria-busy="true" aria-label={m.usersLoading}>
                    <Skeleton width="60%" />
                  </div>
                ) : users.isError ? (
                  <FetchError onRetry={() => void users.refetch()} />
                ) : (
                  <>
                    <form
                      className="lf-toolbar"
                      onSubmit={e => {
                        e.preventDefault()
                        setQuery(term.trim())
                      }}
                    >
                      <Field label={m.searchLabel} width="m">
                        <input
                          type="text"
                          value={term}
                          placeholder={m.searchPlaceholder}
                          data-testid="conclusion-warning-user-search"
                          onChange={e => setTerm(e.target.value)}
                        />
                      </Field>
                      <Button
                        type="submit"
                        variant="secondary"
                        data-testid="conclusion-warning-user-search-submit"
                      >
                        {m.search}
                      </Button>
                    </form>
                    {loaded.length === 0 && offPage.length === 0 ? (
                      <p className="lf-hint">
                        {query.trim() ? m.recipientsEmptySearch : m.recipientsEmpty}
                      </p>
                    ) : (
                      <>
                        {/* One checkbox per row: the design system's grid class puts the rows in a
                            column with a token gap between them (the list never reads as one line). */}
                        <div className="lf-form" data-testid="conclusion-warning-user-list">
                          {loaded.map(u => (
                            <Checkbox
                              key={u.id}
                              label={userLabel(u)}
                              checked={chosen.includes(u.id)}
                              disabled={!chosen.includes(u.id) && chosen.length >= RECIPIENTS_MAX}
                              onChange={checked => toggle(u.id, checked)}
                              data-testid={`conclusion-warning-user-${u.id}`}
                            />
                          ))}
                          {offPage.map((id, index) => {
                            const record = offPageRecords[index]
                            const detail = record?.data

                            if (!detail) {
                              return record?.isError ? (
                                <Checkbox
                                  key={id}
                                  label={m.recipientUnreadable}
                                  checked
                                  onChange={() => toggle(id, false)}
                                  data-testid={`conclusion-warning-user-${id}`}
                                />
                              ) : (
                                <Skeleton key={id} width="60%" />
                              )
                            }

                            return (
                              <Checkbox
                                key={id}
                                label={userLabel(detail)}
                                checked
                                onChange={() => toggle(id, false)}
                                data-testid={`conclusion-warning-user-${id}`}
                              />
                            )
                          })}
                        </div>
                        {loaded.length >= USER_PAGE_SIZE && <p className="lf-hint">{m.recipientsLimit}</p>}
                      </>
                    )}
                  </>
                )}
              </div>
            </Field>
            <FormActions
              saving={save.isPending}
              primary={
                <Button
                  variant="primary"
                  loading={save.isPending}
                  disabled={!canSave}
                  onClick={() =>
                    save.mutate({
                      'stock.conclusion_warning_days': daysNumber,
                      'stock.conclusion_warning_user_ids': chosen,
                    })
                  }
                  data-testid="conclusion-warnings-save"
                >
                  {m.save}
                </Button>
              }
            />
          </>
        )}
      </FormSection>
    </div>
  )
}

/** How a user is named in the list: the name, else the login, and the e-mail in brackets. */
function userLabel(user: { display_name: string; username: string; email: string }): string {
  return `${user.display_name || user.username} (${user.email})`
}

function sameIds(a: string[], b: string[]): boolean {
  if (a.length !== b.length) return false
  const set = new Set(b)
  return a.every(id => set.has(id))
}
