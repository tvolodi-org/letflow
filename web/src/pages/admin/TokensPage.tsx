import { useMemo, useState } from 'react'
import { P, useAccess, roleLabel } from '@/auth/access'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { tokensApi, usersApi } from '@/api/identity'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import type { ApiToken, ApiTokenStatus, IssuedToken, User } from '@/types/api'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DateTimeField } from '@/components/ui/DateField'
import { Dialog } from '@/components/ui/Dialog'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { Select, type SelectOption } from '@/components/ui/Select'
import { StatusPill, type StatusGlyph, type StatusTone } from '@/components/ui/StatusPill'
import { useToast } from '@/hooks/useToast'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { getRetryAfterSeconds } from '@/utils/getRetryAfterSeconds'
import { saveErrorText } from '@/utils/saveError'
import { useFeedbackMessages } from '@/components/ui/feedbackMessages'
import { formatDate as formatLocaleDate } from '@/i18n/format'
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { tokensMessages, type TokensMessages } from './tokensMessages'

// NOTE: the pre-existing hand-rolled table rendered 5 <th> over 7 <td>
// per row (Name/Created/Expires/Status/Actions headers, but
// user/roles/expires/created/revoked/status/actions cells) -- a
// pre-existing header/cell mismatch bug, not introduced here. DataTable's
// column model is 1:1 (one header per accessor), so it cannot reproduce
// that mismatch; the column list below names all 7 cells with their
// correct headers as an unavoidable side effect of adopting the
// primitive, not a deliberate functional fix.

type TokenRow = ApiToken & {
  token_id?: string
  user_display_name?: string
  user_id?: string
  roles?: string[]
}

interface StatusPresentation {
  label: keyof TokensMessages
  tone: StatusTone
  glyph: StatusGlyph
}

// GH 2589: one label and one mark per effective status. Only `active` uses
// the success colour; a Record over ApiTokenStatus keeps this exhaustive.
// The status is a StatusPill: a word and a mark, never colour alone.
const TOKEN_STATUS_PRESENTATION: Record<ApiTokenStatus, StatusPresentation> = {
  active: { label: 'statusActive', tone: 'success', glyph: 'dot' },
  revoked: { label: 'statusRevoked', tone: 'neutral', glyph: 'dash' },
  expired: { label: 'statusExpired', tone: 'warning', glyph: 'half' },
  owner_inactive: { label: 'statusOwnerInactive', tone: 'danger', glyph: 'triangle' },
}

const UNKNOWN_STATUS: StatusPresentation = { label: 'statusUnknown', tone: 'neutral', glyph: 'ring' }

/** The wire value is not trusted to be one of the four: anything else, or a
 *  missing status, is shown as a neutral "Unknown", never as active. */
function tokenStatusPresentation(status: string | undefined): StatusPresentation {
  if (status !== undefined && Object.hasOwn(TOKEN_STATUS_PRESENTATION, status)) {
    return TOKEN_STATUS_PRESENTATION[status as ApiTokenStatus]
  }
  return UNKNOWN_STATUS
}

function tokenId(token: TokenRow): string {
  return token.token_id ?? token.id ?? ''
}

/** Issuer display: the user's display name when the page's user list has
 *  them, else the raw id; a dash for legacy tokens with no issuer. */
function tokenIssuerLabel(token: TokenRow, usersById: Map<string, User>): string {
  const issuerId = token.issuer_user_id
  if (!issuerId) return '—'
  return usersById.get(issuerId)?.display_name ?? issuerId
}

function tokenUserLabel(token: TokenRow, usersById: Map<string, User>, tm: TokensMessages): string {
  const userId = token.user_id ?? ''
  if (token.user_display_name) return token.user_display_name
  const user = usersById.get(userId)
  if (user) return `${user.display_name} <${user.email}>`
  return userId || tm.unknownUser
}

function tokenRoleLabel(token: TokenRow, uiLocale: UiLocale): string {
  return (token.roles ?? []).map((name) => roleLabel(name, uiLocale)).join(', ')
}

function formatDate(value: string | null | undefined, tm: TokensMessages): string {
  if (!value) return tm.never
  const parsed = new Date(value)
  return Number.isNaN(parsed.getTime()) ? value : formatLocaleDate(parsed)
}

export default function TokensPage() {
  const uiLocale = useUiLocale()
  const tm = tokensMessages[uiLocale]
  const canManage = useAccess().can(P.TokensManage)
  const qc = useQueryClient()
  const tenantKeys = useTenantScopedQueryKeys()
  const toast = useToast()
  const feedback = useFeedbackMessages()
  const [creating, setCreating] = useState(false)
  const [form, setForm] = useState({ user_id: '', roles: '', expires_at: '' })
  /** What the expiry field reports: a date without a time is not a moment (GUI audit F23). */
  const [expiryProblem, setExpiryProblem] = useState<string | null>(null)
  const [issuedToken, setIssuedToken] = useState<IssuedToken | null>(null)
  const [createError, setCreateError] = useState('')
  const [pendingRevoke, setPendingRevoke] = useState<TokenRow | null>(null)

  const { data: tokenList, isLoading, isError, error, refetch } = useQuery({
    queryKey: tenantKeys.admin.tokens(),
    queryFn: () => tokensApi.list(),
  })

  const { data: users } = useQuery({
    queryKey: tenantKeys.admin.users({ page_size: 200 }),
    queryFn: () => usersApi.list({ page_size: 200 }),
  })

  const tokenItems = useMemo(() => (tokenList?.items ?? []) as TokenRow[], [tokenList?.items])
  const usersById = useMemo(() => new Map((users?.items ?? []).map((user) => [user.id ?? user.user_id ?? '', user])), [users?.items])
  const rendererState: RendererState = isLoading ? 'loading' : isError ? classifyError(error) : 'success'

  /** The target user of a token: a plain list of the people of the company. The shared
   *  search-and-choose picker for it is the task of REQ-972 (T-5412); until then the list
   *  stands as it is, in the shared field. */
  const userOptions = useMemo<SelectOption[]>(
    () =>
      (users?.items ?? []).map((user) => {
        const id = user.id ?? user.user_id ?? ''
        return { value: id, label: `${user.display_name} (${user.email})` }
      }),
    [users?.items],
  )

  const createToken = useMutation({
    mutationFn: () => {
      const roles = form.roles.split(',').map((role) => role.trim()).filter(Boolean)
      if (!form.user_id) throw new Error(tm.selectUserError)
      if (roles.length === 0) throw new Error(tm.rolesRequiredError)
      return tokensApi.create({
        user_id: form.user_id,
        roles,
        expires_at: form.expires_at || undefined,
      })
    },
    onSuccess: (res) => {
      qc.invalidateQueries({ queryKey: tenantKeys.admin.tokens() })
      setIssuedToken(res)
      setCreating(false)
      setCreateError('')
      setForm({ user_id: '', roles: '', expires_at: '' })
    },
    // The wording of the server never reaches the screen: a refusal is named by its class
    // (saveErrorText, the shared rule of T-1553). The check of the form above keeps its own words.
    onError: (error) =>
      setCreateError(
        typeof (error as { status?: unknown })?.status === 'number'
          ? saveErrorText(error, feedback)
          : (error as Error).message,
      ),
  })

  /** The check of the form before the server is asked: its own words reach the screen. */
  function checkIssue(): string | null {
    if (!form.user_id) return tm.selectUserError
    if (form.roles.split(',').map((role) => role.trim()).filter(Boolean).length === 0) return tm.rolesRequiredError
    return null
  }

  function submitIssue(): void {
    const problem = checkIssue()
    if (problem != null) {
      setCreateError(problem)
      return
    }
    setCreateError('')
    createToken.mutate()
  }

  const revokeToken = useMutation({
    mutationFn: (id: string) => tokensApi.revoke(id),
    onSuccess: () => qc.invalidateQueries({ queryKey: tenantKeys.admin.tokens() }),
  })

  // The revoked row is struck through and quiet. The class is in the shared style:
  // no inline style for colour.
  const revokedClass = (token: TokenRow): string => (token.revoked_at ? 'lf-tokens__revoked' : '')

  const columns: DataTableColumn<TokenRow>[] = [
    { id: 'name', header: tm.colName, accessor: (token) => <span className={revokedClass(token)}>{tokenUserLabel(token, usersById, tm)}</span> },
    {
      id: 'roles',
      header: tm.colRoles,
      accessor: (token) => <span className={`lf-muted ${revokedClass(token)}`}>{tokenRoleLabel(token, uiLocale)}</span>,
    },
    {
      id: 'expires',
      header: tm.colExpires,
      accessor: (token) => <span className={`lf-muted ${revokedClass(token)}`}>{formatDate(token.expires_at, tm)}</span>,
    },
    {
      id: 'created',
      header: tm.colCreated,
      accessor: (token) => <span className={`lf-muted ${revokedClass(token)}`}>{formatDate(token.created_at, tm)}</span>,
    },
    {
      id: 'issuer',
      header: tm.colIssuedBy,
      accessor: (token) => <span className={`lf-muted ${revokedClass(token)}`}>{tokenIssuerLabel(token, usersById)}</span>,
    },
    {
      id: 'revoked',
      header: tm.colRevoked,
      accessor: (token) => <span className={`lf-muted ${revokedClass(token)}`}>{formatDate(token.revoked_at, tm)}</span>,
    },
    {
      id: 'status',
      header: tm.colStatus,
      accessor: (token) => {
        const { label: labelKey, tone, glyph } = tokenStatusPresentation(token.status)
        return (
          <StatusPill data-testid="token-status" tone={tone} glyph={glyph}>
            {tm[labelKey]}
          </StatusPill>
        )
      },
    },
    {
      id: 'actions',
      header: tm.colActions,
      accessor: (token) => {
        const revoked = Boolean(token.revoked_at)
        return canManage && !revoked ? (
          <Button variant="danger" size="sm" onClick={() => setPendingRevoke(token)}>
            {tm.revoke}
          </Button>
        ) : null
      },
    },
  ]

  return (
    <div className="lf-tokens">
      <PageHeader
        title={tm.title}
        actions={
          canManage && (
            // Rule 28: one filled button. While the issue form is open its button is the filled one.
            <Button
              variant={creating ? 'secondary' : 'primary'}
              onClick={() => { setCreating(true); setIssuedToken(null); setCreateError('') }}
            >
              {tm.issueAction}
            </Button>
          )
        }
      />

      {creating && (
        <section className="lf-card" data-testid="token-issue-form">
          <div className="lf-card__head">
            <h3 className="lf-card__title">{tm.issueTitle}</h3>
          </div>
          <div className="lf-card__body lf-tokens__stack">
            {createError && (
              <div data-testid="token-create-error">
                <Banner tone="danger">{createError}</Banner>
              </div>
            )}
            <Select
              data-testid="token-user-field"
              label={tm.targetUser}
              width="l"
              options={userOptions}
              value={form.user_id}
              onChange={(value) => setForm((p) => ({ ...p, user_id: value }))}
              placeholder={tm.selectUser}
            />
            <Field data-testid="token-roles-field" label={tm.roleSet} width="l">
              <input
                value={form.roles}
                onChange={(e) => setForm((p) => ({ ...p, roles: e.target.value }))}
                placeholder={tm.rolesPlaceholder}
              />
            </Field>
            {/* The expiry is typed in the shared date-time field: the browser's own input shows mm/dd/yyyy on a ru
                screen (GUI audit F23). The field takes and gives `YYYY-MM-DDTHH:mm`, so the body stays as it was. */}
            <DateTimeField
              label={tm.expiryDate}
              optional
              showErrors={expiryProblem !== null}
              value={form.expires_at}
              onChange={(v) => setForm((p) => ({ ...p, expires_at: v }))}
              onProblem={setExpiryProblem}
            />
            <p className="lf-muted">{tm.generatedOnce}</p>
            <div className="lf-btn-row">
              {/* A half-filled expiry is not a moment: the button waits for the pair and the field says what is missing. */}
              <Button variant="primary" disabled={expiryProblem !== null} onClick={submitIssue}>{tm.issueSubmit}</Button>
              <Button variant="secondary" onClick={() => { setCreating(false); setCreateError('') }}>{tm.cancel}</Button>
            </div>
          </div>
        </section>
      )}

      <QueryStateBoundary
        state={rendererState}
        onRetry={() => { void refetch() }}
        rateLimitRetryAfter={
          rendererState === 'rate-limit' ? getRetryAfterSeconds(error) : undefined
        }
        columns={[{ widthPercent: 25 }, { widthPercent: 20 }, { widthPercent: 20 }, { widthPercent: 15 }, { widthPercent: 20 }]}
      >
      <DataTable
        columns={columns}
        data={tokenItems}
        emptyMessage={tm.empty}
      />
      </QueryStateBoundary>

      {/* The new token is shown once: the value, the sentence that it is not shown again and the copy button. */}
      <Dialog
        open={issuedToken != null}
        testId="token-issued-dialog"
        title={tm.issuedDialog}
        confirmText={tm.copyToken}
        cancelText={tm.close}
        onConfirm={() => {
          if (!issuedToken) return
          void navigator.clipboard.writeText(issuedToken.token_value)
          toast.success(tm.copied)
        }}
        onCancel={() => setIssuedToken(null)}
      >
        <div className="lf-tokens__stack">
          <p data-testid="issued-token-once">{tm.shownOnce}</p>
          <code data-testid="issued-token-value" className="mono lf-tokens__value">{issuedToken?.token_value}</code>
        </div>
      </Dialog>

      <Dialog
        open={pendingRevoke != null}
        testId="token-revoke-dialog"
        title={tm.revokeTitle}
        confirmText={tm.revokeConfirm}
        cancelText={tm.cancel}
        confirmVariant="danger"
        onConfirm={() => {
          if (pendingRevoke) revokeToken.mutate(tokenId(pendingRevoke))
          setPendingRevoke(null)
        }}
        onCancel={() => setPendingRevoke(null)}
      >
        <p>{tm.revokeText}</p>
      </Dialog>
    </div>
  )
}
