import { useState } from 'react'
import { P, useAccess, roleLabel } from '@/auth/access'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { usersApi, rolesApi } from '@/api/identity'
import { useCreateUserSignIn } from '@/hooks/useAdminUsers'
import { TemporaryPasswordPanel } from '@/components/admin/users/TemporaryPasswordPanel'
import { Banner } from '@/components/ui/Banner'
import { Checkbox } from '@/components/ui/Checkbox'
import { Field } from '@/components/ui/Field'
import { FilterBar } from '@/components/ui/FilterBar'
import { PageHeader } from '@/components/ui/PageHeader'
import { StatusPill } from '@/components/ui/StatusPill'
import { Search, X } from 'lucide-react'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import type { User } from '@/types/api'
import { useNavigate } from 'react-router-dom'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Button } from '@/components/ui/Button'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { getRetryAfterSeconds } from '@/utils/getRetryAfterSeconds'
import { formatDate } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { fillFeedback, useFeedbackMessages } from '@/components/ui/feedbackMessages'
import { saveErrorText } from '@/utils/saveError'
import { usersMessages, type UsersMessages } from './usersMessages'
import { fillReason, signInErrorText, signInMessages } from './signInMessages'

function roleList(user: User): string[] {
  return Array.isArray(user.roles) ? user.roles : []
}

/** The fields of the New user form that the server refuses a user without (`Routers.Identity` `@create_schema`),
 *  with the server's limit of characters. The password is not one of them. */
const REQUIRED_FIELDS = { username: 'errorUsername', display_name: 'errorDisplayName', email: 'errorEmail' } as const
type RequiredField = keyof typeof REQUIRED_FIELDS
type FieldErrors = Partial<Record<RequiredField, string>>
const MAX_CHARS = 255

function isRequiredField(key: string): key is RequiredField {
  return key in REQUIRED_FIELDS
}

/** The refusal of the server, field by field: the `errors` list of a 422, or the 409 of a taken username. Only the
 *  field name and the constraint are read; the server's message never reaches the screen. */
function serverFieldErrors(err: unknown, m: UsersMessages): FieldErrors {
  const { status, details } = (err ?? {}) as { status?: unknown; details?: unknown }
  if (status === 409) return { username: m.errorUsernameTaken }
  const out: FieldErrors = {}
  if (status !== 422 || !Array.isArray(details)) return out
  for (const item of details as { field?: unknown; constraint?: unknown }[]) {
    if (typeof item?.field !== 'string' || !isRequiredField(item.field)) continue
    out[item.field] = item.constraint === 'max_length'
      ? fillFeedback(m.errorTooLong, { n: MAX_CHARS })
      : m[REQUIRED_FIELDS[item.field]]
  }
  return out
}

function displayUsername(user: User, fallback: string): string {
  if (typeof user.username === 'string' && user.username.length > 0) return user.username
  if (typeof user.email === 'string' && user.email.length > 0) {
    return user.email.split('@')[0]
  }
  return fallback
}

export default function UsersPage() {
  const canManage = useAccess().can(P.UsersGroupsRolesManage)
  const navigate = useNavigate()
  const qc = useQueryClient()
  const tenantKeys = useTenantScopedQueryKeys()
  const [creating, setCreating] = useState(false)
  const [searchDraft, setSearchDraft] = useState('')
  const [searchApplied, setSearchApplied] = useState('')
  const [form, setForm] = useState({ username: '', email: '', display_name: '', password: '' })
  const [createRoleIds, setCreateRoleIds] = useState<string[]>([])
  const [error, setError] = useState<string | null>(null)
  const [fieldErrors, setFieldErrors] = useState<FieldErrors>({})
  const feedback = useFeedbackMessages()
  const uiLocale = useUiLocale()
  const signIn = useCreateUserSignIn()
  const [withSignIn, setWithSignIn] = useState(false)
  // Result of "Create sign-in now"; the password lives only in this state, never in a cache.
  const [signInResult, setSignInResult] = useState<
    | { kind: 'created'; userId: string; username: string; password: string }
    | { kind: 'refused'; userId: string; text: string }
    | null
  >(null)

  const usersQueryKey = tenantKeys.admin.users({ search: searchApplied || undefined })

  const { data, isLoading, isError, error: queryError, refetch } = useQuery({
    queryKey: usersQueryKey,
    queryFn: () => usersApi.list({ search: searchApplied || undefined }),
  })

  const { data: roles } = useQuery({
    queryKey: tenantKeys.admin.roles(),
    queryFn: () => rolesApi.list(),
  })

  const createUser = useMutation({
    mutationFn: () => usersApi.create({ ...form, role_ids: createRoleIds }),
    onSuccess: (createdUser) => {
      qc.invalidateQueries({ queryKey: tenantKeys.admin.users() })
      setCreating(false)
      setForm({ username: '', email: '', display_name: '', password: '' })
      setCreateRoleIds([])
      if (!withSignIn) {
        navigate(`/admin/users/${createdUser.id}`)
        return
      }
      setWithSignIn(false)
      const m = signInMessages[uiLocale]
      signIn.mutate(createdUser.id, {
        onSuccess: (data) => {
          setSignInResult({ kind: 'created', userId: createdUser.id, username: data.user?.username ?? createdUser.username, password: data.temporary_password })
          signIn.reset()
        },
        onError: (e) => setSignInResult({ kind: 'refused', userId: createdUser.id, text: fillReason(m.createdNoSignIn, signInErrorText(e, m, feedback)) }),
      })
    },
    onError: (e) => {
      const refused = serverFieldErrors(e, usersMessages[uiLocale])
      setFieldErrors(refused)
      // A taken username is said at its field; the text of a 409 ("changed in the meantime") would be wrong here.
      setError((e as { status?: unknown })?.status === 409 && refused.username ? null : saveErrorText(e, feedback))
    },
  })

  function save(): void {
    const empty: FieldErrors = {}
    for (const key of Object.keys(REQUIRED_FIELDS) as RequiredField[]) {
      if (form[key].trim() === '') empty[key] = usersMessages[uiLocale][REQUIRED_FIELDS[key]]
    }
    setFieldErrors(empty)
    const refused = Object.keys(empty).length > 0
    setError(refused ? feedback.saveInvalid : null)
    if (!refused) createUser.mutate()
  }

  function toggleRole(roleId: string, selectedIds: string[], setter: (next: string[]) => void): void {
    setter(selectedIds.includes(roleId) ? selectedIds.filter((id) => id !== roleId) : [...selectedIds, roleId])
  }

  const um = usersMessages[uiLocale]
  const sm = signInMessages[uiLocale]
  const columns: DataTableColumn<User>[] = [
    { id: 'username', header: um.username, accessor: (user: User) => displayUsername(user, um.noUsername) },
    { id: 'display_name', header: um.displayName, accessor: (u) => u.display_name },
    { id: 'email', header: um.email, accessor: (u) => u.email },
    {
      id: 'roles',
      header: um.roles,
      accessor: (u) => (
        <span className="lf-muted">{roleList(u).map((name) => roleLabel(name, uiLocale)).join(', ')}</span>
      ),
    },
    {
      id: 'status',
      header: um.status,
      accessor: (u) => (
        <StatusPill tone={u.status === 'active' ? 'success' : 'neutral'} glyph={u.status === 'active' ? 'dot' : 'ring'}>
          {u.status === 'active' ? um.active : um.inactive}
        </StatusPill>
      ),
    },
    { id: 'created', header: um.created, accessor: (u) => formatDate(u.inserted_at, { year: 'numeric', month: 'short', day: 'numeric' }, uiLocale) },
  ]

  const clearSearch = () => {
    setSearchDraft('')
    setSearchApplied('')
  }

  return (
    <div className="lf-users">
      <PageHeader
        title={um.title}
        actions={
          canManage && (
            <>
              <span data-testid="admin-users-import">
                <Button variant="secondary" onClick={() => navigate('/admin/users/import')}>
                  {um.importButton}
                </Button>
              </span>
              <span data-testid="admin-users-new">
                {/* Rule 28: one filled button. While the create form is open its button is the filled one. */}
                <Button variant={creating ? 'secondary' : 'primary'} onClick={() => setCreating(true)}>
                  {um.newUser}
                </Button>
              </span>
            </>
          )
        }
      />

      <FilterBar
        search={
          <Field
            label={um.searchPlaceholder}
            hideLabel
            width="l"
            leadingIcon={<Search className="lf-icon" aria-hidden="true" />}
            trailing={
              searchDraft !== '' ? (
                <Button variant="ghost" size="sm" iconOnly label={um.clearSearch} icon={<X className="lf-icon" aria-hidden="true" />} onClick={clearSearch} />
              ) : undefined
            }
          >
            <input
              type="search"
              className="lf-users__search"
              data-testid="admin-users-search"
              value={searchDraft}
              placeholder={um.searchPlaceholder}
              onChange={(e) => setSearchDraft(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === 'Enter') setSearchApplied(searchDraft)
              }}
            />
          </Field>
        }
      >
        <Button variant="secondary" onClick={() => setSearchApplied(searchDraft)}>
          {um.apply}
        </Button>
      </FilterBar>

      <div aria-live="polite" data-testid="admin-users-sign-in-live" className="lf-users__live">
        {signInResult?.kind === 'created' && (
          <TemporaryPasswordPanel
            username={signInResult.username}
            password={signInResult.password}
            messages={sm}
            onClose={() => setSignInResult(null)}
            extraAction={
              <span data-testid="sign-in-open-user">
                <Button variant="secondary" size="sm" type="button" onClick={() => navigate(`/admin/users/${signInResult.userId}`)}>{sm.openUser}</Button>
              </span>
            }
          />
        )}
        {signInResult?.kind === 'refused' && (
          <Banner
            tone="danger"
            action={
              <span data-testid="sign-in-open-user">
                <Button variant="secondary" size="sm" type="button" onClick={() => navigate(`/admin/users/${signInResult.userId}`)}>{sm.openUser}</Button>
              </span>
            }
          >
            {signInResult.text}
          </Banner>
        )}
      </div>

      {creating && (
        <section className="lf-card">
          <div className="lf-card__head">
            <h3 className="lf-card__title">{um.createUser}</h3>
          </div>
          <div className="lf-card__body lf-users__stack">
            {error && (
              <div data-testid="admin-users-save-error">
                <Banner tone="danger">{error}</Banner>
              </div>
            )}
            {([
              { key: 'username', label: um.username, type: 'text' },
              { key: 'display_name', label: um.displayName, type: 'text' },
              { key: 'email', label: um.email, type: 'email' },
              { key: 'password', label: um.password, type: 'password' },
            ] as const).map((f) => (
              <Field
                key={f.key}
                label={f.label}
                width="l"
                required={isRequiredField(f.key)}
                error={isRequiredField(f.key) ? fieldErrors[f.key] : undefined}
              >
                <input
                  type={f.type}
                  value={form[f.key]}
                  onChange={(e) => {
                    setForm((p) => ({ ...p, [f.key]: e.target.value }))
                    setFieldErrors((p) => ({ ...p, [f.key]: undefined }))
                  }}
                />
              </Field>
            ))}

            <div role="group" aria-label={um.roles} className="lf-users__checks">
              <span className="lf-label">{um.roles}</span>
              {(roles?.items ?? []).map((role) => (
                <Checkbox
                  key={role.id}
                  name="role_ids"
                  checked={createRoleIds.includes(role.id)}
                  onChange={() => toggleRole(role.id, createRoleIds, setCreateRoleIds)}
                  label={roleLabel(role.name, uiLocale)}
                />
              ))}
            </div>

            <Checkbox data-testid="admin-users-create-sign-in" checked={withSignIn} onChange={setWithSignIn} label={sm.checkbox} />

            <div className="lf-btn-row">
              <Button variant="primary" loading={createUser.isPending} onClick={save}>
                {um.createUser}
              </Button>
              <Button variant="secondary" onClick={() => { setCreating(false); setError(null); setFieldErrors({}); setWithSignIn(false) }}>
                {um.cancel}
              </Button>
            </div>
          </div>
        </section>
      )}

      <QueryStateBoundary
        state={isLoading ? 'loading' : isError ? classifyError(queryError) : 'success' as RendererState}
        onRetry={() => { void refetch() }}
        rateLimitRetryAfter={
          isError && classifyError(queryError) === 'rate-limit'
            ? getRetryAfterSeconds(queryError)
            : undefined
        }
        columns={[{ widthPercent: 20 }, { widthPercent: 25 }, { widthPercent: 25 }, { widthPercent: 15 }, { widthPercent: 10 }, { widthPercent: 5 }]}
      >
      <div data-testid="admin-users-table">
        <DataTable
          columns={columns}
          data={data?.items ?? []}
          emptyMessage={searchApplied ? fillFeedback(um.emptySearch, { term: searchApplied }) : um.empty}
          emptyText={!searchApplied && canManage ? um.emptyHint : undefined}
        />
      </div>
      </QueryStateBoundary>
    </div>
  )
}
