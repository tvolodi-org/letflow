import { useEffect, useMemo, useRef, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { P, useAccess, AccessPending, roleLabel, roleDescription } from '@/auth/access'
import { DeactivateUserDialog } from '@/components/admin/users/DeactivateUserDialog'
import { TemporaryPasswordPanel } from '@/components/admin/users/TemporaryPasswordPanel'
import { PasswordResetDialog } from '@/components/admin/users/PasswordResetDialog'
import { CoreHelpLink } from '@/pages/help/CoreHelpLink'
import { useAdminGroups, useAdminRoles, useCreateUserSignIn, useAdminUser, useDeactivateAdminUser, useSendPasswordResetInstructions, useUpdateAdminUser } from '@/hooks/useAdminUsers'
import type { User } from '@/types/api'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { PageTypeDeclaration } from '@/components/layout/pageType'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { useFeedbackMessages } from '@/components/ui/feedbackMessages'
import { saveErrorText } from '@/utils/saveError'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { usersMessages } from './usersMessages'
import UserCustomRolesLine from './UserCustomRolesLine'
import { signInErrorText, signInMessages } from './signInMessages'
import { conflictText, fillEmail, hintText, passwordResetBlock, passwordResetMessages } from './passwordResetMessages'

function userId(user: User): string {
  return user.user_id ?? user.id
}

function userStatus(user: User): 'ACTIVE' | 'INACTIVE' {
  if (user.status === 'active') return 'ACTIVE'
  if (user.status === 'inactive') return 'INACTIVE'
  return user.is_active ? 'ACTIVE' : 'INACTIVE'
}

export default function UserDetailPage() {
  const { userId: routeUserId = '' } = useParams()
  const navigate = useNavigate()
  const access = useAccess()
  const feedback = useFeedbackMessages()
  const uiLocale = useUiLocale()
  const pm = passwordResetMessages[uiLocale]
  const sm = signInMessages[uiLocale]
  const um = usersMessages[uiLocale]
  const isAllowed = access.can(P.UsersGroupsRolesManage)

  const userQuery = useAdminUser(routeUserId)
  const rolesQuery = useAdminRoles()
  const groupsQuery = useAdminGroups()
  const updateUser = useUpdateAdminUser(routeUserId)
  const deactivateUser = useDeactivateAdminUser(routeUserId)
  const sendReset = useSendPasswordResetInstructions(routeUserId)
  const createSignIn = useCreateUserSignIn()

  const [displayName, setDisplayName] = useState('')
  const [email, setEmail] = useState('')
  const [status, setStatus] = useState<'ACTIVE' | 'INACTIVE'>('ACTIVE')
  const [selectedRoleIds, setSelectedRoleIds] = useState<string[]>([])
  const [selectedGroupIds, setSelectedGroupIds] = useState<string[]>([])
  const [showDeactivate, setShowDeactivate] = useState(false)
  const [submitMessage, setSubmitMessage] = useState<string | null>(null)
  const [showReset, setShowReset] = useState(false)
  const [resetMessage, setResetMessage] = useState<{ tone: 'success' | 'danger'; text: string } | null>(null)
  // The temporary password lives only here (never in a query or mutation cache) and leaves with Close or unmount.
  const [signInPanel, setSignInPanel] = useState<{ username: string; password: string } | null>(null)
  const [signInMessage, setSignInMessage] = useState<string | null>(null)
  const formRef = useRef<HTMLFormElement>(null)

  useEffect(() => {
    if (!userQuery.data) return
    const user = userQuery.data
    setDisplayName(user.display_name)
    setEmail(user.email)
    setStatus(userStatus(user))
    setSelectedRoleIds(user.role_ids ?? [])
    setSelectedGroupIds(user.group_ids ?? [])
  }, [userQuery.data])

  const pageUserId = useMemo(() => {
    if (!userQuery.data) return routeUserId
    return userId(userQuery.data) || routeUserId
  }, [routeUserId, userQuery.data])

  // Decided on the loaded record, not on unsaved form edits, so the button never offers what the route would refuse.
  const resetBlock = userQuery.data ? passwordResetBlock(userQuery.data) : null
  const storedEmail = userQuery.data?.email ?? ''

  // T-5101: the type of the page is declared in EVERY state of the screen (this page has no header of its own).
  if (!access.isReady)
    return (
      <>
        <PageTypeDeclaration type="form" />
        <AccessPending access={access} />
      </>
    )

  if (!isAllowed) {
    return (
      <div style={{ padding: '1.5rem' }}>
        <PageTypeDeclaration type="form" />
        <h2>{um.detailTitle}</h2>
        <p>{um.noPermission}</p>
      </div>
    )
  }

  return (
    <div style={{ padding: '1.5rem', maxWidth: 900 }}>
      <PageTypeDeclaration type="form" />
      <div style={{ display: 'flex', gap: 8, alignItems: 'center', marginBottom: 12 }}>
        <Button variant="ghost" size="sm" onClick={() => navigate('/admin/users')}>{um.back}</Button>
        <h2 style={{ margin: 0 }}>{um.detailTitle}</h2>
      </div>

      <QueryStateBoundary
        state={(userQuery.isLoading ? 'loading' : userQuery.isError ? classifyError(userQuery.error) : 'success') as RendererState}
        onRetry={() => { void userQuery.refetch() }}
        columns={[{ widthPercent: 50 }, { widthPercent: 50 }]}
      >
      {userQuery.data && (
        <form
          ref={formRef}
          data-testid="admin-user-detail-form"
          onSubmit={(event) => {
            event.preventDefault()
            setSubmitMessage(null)
            updateUser.mutate(
              {
                display_name: displayName.trim(),
                email: email.trim(),
                // Backend accepts only lowercase "active"/"inactive" (ISS-0814)
                status: status.toLowerCase() as 'active' | 'inactive',
                is_active: status === 'ACTIVE',
                role_ids: selectedRoleIds,
                group_ids: selectedGroupIds,
              },
              {
                onSuccess: () => setSubmitMessage(um.saved),
                onError: (error) => setSubmitMessage(saveErrorText(error, feedback)),
              },
            )
          }}
        >
          <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 12 }}>
            <label>
              <span style={{ display: 'block', fontWeight: 600, marginBottom: 4 }}>{um.username}</span>
              <input value={userQuery.data.username ?? ''} disabled readOnly data-testid="admin-user-username" />
            </label>
            {/* The label names the control (htmlFor/id) and does not wrap it: a browser robot
                looks a field up by the text of its label, and a label that wraps the select
                reads the option texts with it ("StatusACTIVEINACTIVE"), so the lookup by the
                label never resolved (BP-TENANT-ADMIN-06, T-4935). */}
            <div>
              <label htmlFor="admin-user-status" style={{ display: 'block', fontWeight: 600, marginBottom: 4 }}>{um.status}</label>
              <select id="admin-user-status" value={status} onChange={(event) => setStatus(event.target.value as 'ACTIVE' | 'INACTIVE')} data-testid="admin-user-status">
                <option value="ACTIVE">{um.active}</option>
                <option value="INACTIVE">{um.inactive}</option>
              </select>
            </div>
            <label>
              <span style={{ display: 'block', fontWeight: 600, marginBottom: 4 }}>{um.displayName}</span>
              <input value={displayName} onChange={(event) => setDisplayName(event.target.value)} data-testid="admin-user-display-name" />
            </label>
            <label>
              <span style={{ display: 'block', fontWeight: 600, marginBottom: 4 }}>{um.email}</span>
              <input type="email" value={email} onChange={(event) => setEmail(event.target.value)} data-testid="admin-user-email" />
            </label>
          </div>

          <div style={{ marginTop: 16 }}>
            <h3 style={{ marginBottom: 8 }}>{um.roleAssignments}</h3>
            <div style={{ border: '1px solid var(--border-default)', borderRadius: 6, padding: 10 }}>
              {(rolesQuery.data?.items ?? []).map((role) => {
                const checked = selectedRoleIds.includes(role.id)
                return (
                  <label key={role.id} style={{ display: 'block', marginBottom: 6 }}>
                    <input
                      type="checkbox"
                      checked={checked}
                      onChange={(event) => {
                        setSelectedRoleIds((prev) => {
                          if (event.target.checked) return [...prev, role.id]
                          return prev.filter((id) => id !== role.id)
                        })
                      }}
                    />
                    {' '}{roleLabel(role.name, uiLocale)}
                    {roleDescription(role.name, uiLocale) && (
                      <span style={{ display: 'block', fontSize: 'var(--text-xs)', color: 'var(--text-secondary)' }}>
                        {roleDescription(role.name, uiLocale)}
                      </span>
                    )}
                  </label>
                )
              })}
            </div>
            <UserCustomRolesLine
              groupIds={userQuery.data.group_ids ?? []}
              roles={rolesQuery.data?.items ?? []}
              groups={(groupsQuery.data?.items ?? []).map((g) => ({ id: g.group_id ?? g.id, label: g.display_name || g.name }))}
            />
          </div>

          <div style={{ marginTop: 16 }}>
            <h3 style={{ marginBottom: 8 }}>{um.groupMemberships}</h3>
            <div style={{ border: '1px solid var(--border-default)', borderRadius: 6, padding: 10 }}>
              {(groupsQuery.data?.items ?? []).map((group) => {
                const gid = group.group_id ?? group.id
                const checked = selectedGroupIds.includes(gid)
                return (
                  <label key={gid} style={{ display: 'block', marginBottom: 6 }}>
                    <input
                      type="checkbox"
                      checked={checked}
                      onChange={(event) => {
                        setSelectedGroupIds((prev) => {
                          if (event.target.checked) return [...prev, gid]
                          return prev.filter((id) => id !== gid)
                        })
                      }}
                    />
                    {' '}{group.display_name || group.name}
                  </label>
                )
              })}
            </div>
          </div>

          <div style={{ marginTop: 'var(--space-4)', display: 'grid', gap: 'var(--space-2)' }}>
            {resetBlock === null ? (
              <span data-testid="admin-user-send-reset">
                <Button
                  variant="secondary"
                  size="md"
                  type="button"
                  disabled={sendReset.isPending}
                  onClick={() => { setResetMessage(null); setShowReset(true) }}
                >
                  {pm.button}
                </Button>
              </span>
            ) : (
              <div data-testid="admin-user-reset-hint"><Banner tone="info">{hintText(resetBlock, pm)}</Banner></div>
            )}
            {userQuery.data.auth_source === 'internal' && (
              <span data-testid="admin-user-create-sign-in">
                <Button
                  variant="secondary"
                  size="md"
                  type="button"
                  disabled={createSignIn.isPending}
                  onClick={() => {
                    setSignInMessage(null)
                    createSignIn.mutate(pageUserId, {
                      onSuccess: (data) => {
                        setSignInPanel({ username: data.user?.username ?? userQuery.data?.username ?? '', password: data.temporary_password })
                        createSignIn.reset()
                      },
                      onError: (error) => setSignInMessage(signInErrorText(error, sm, feedback)),
                    })
                  }}
                >
                  {createSignIn.isPending ? sm.creating : sm.action}
                </Button>
              </span>
            )}
            <span data-testid="admin-user-reset-help"><CoreHelpLink topic="passwordReset" /></span>
            <div aria-live="polite" data-testid="admin-user-sign-in-live">
              {signInMessage && <Banner tone="danger">{signInMessage}</Banner>}
              {signInPanel && (
                <TemporaryPasswordPanel
                  username={signInPanel.username}
                  password={signInPanel.password}
                  messages={sm}
                  onClose={() => setSignInPanel(null)}
                />
              )}
            </div>
            {/* Always rendered: a live region that exists before its text arrives is announced reliably. */}
            <div aria-live="polite" data-testid="admin-user-reset-live">
              {resetMessage && (
                <div data-testid="admin-user-reset-message">
                  <Banner tone={resetMessage.tone}>{resetMessage.text}</Banner>
                </div>
              )}
            </div>
          </div>

          {submitMessage && <p role="status" data-testid="admin-user-submit-message">{submitMessage}</p>}

          <div style={{ display: 'flex', gap: 8, marginTop: 16 }}>
            <span data-testid="admin-user-save">
              <Button
                variant="primary"
                size="md"
                loading={updateUser.isPending}
                onClick={() => formRef.current?.requestSubmit()}
              >
                {updateUser.isPending ? um.saving : um.save}
              </Button>
            </span>
            {status === 'ACTIVE' && (
              <span data-testid="admin-user-deactivate">
                <Button variant="secondary" size="md" onClick={() => setShowDeactivate(true)}>
                  {um.deactivate}
                </Button>
              </span>
            )}
          </div>
        </form>
      )}
      </QueryStateBoundary>

      <PasswordResetDialog
        open={showReset}
        email={storedEmail}
        isSubmitting={sendReset.isPending}
        messages={pm}
        onCancel={() => setShowReset(false)}
        onConfirm={() => {
          sendReset.mutate(undefined, {
            onSuccess: () => {
              setShowReset(false)
              setResetMessage({ tone: 'success', text: fillEmail(pm.sent, storedEmail) })
            },
            onError: (error) => {
              setShowReset(false)
              const status = (error as { status?: unknown })?.status
              const detail = (error as { details?: { detail?: unknown } })?.details?.detail
              setResetMessage({ tone: 'danger', text: status === 409 ? conflictText(detail, pm) ?? saveErrorText(error, feedback) : saveErrorText(error, feedback) })
            },
          })
        }}
      />

      <DeactivateUserDialog
        open={showDeactivate}
        displayName={displayName || pageUserId}
        isSubmitting={deactivateUser.isPending}
        messages={um}
        onCancel={() => setShowDeactivate(false)}
        onConfirm={() => {
          deactivateUser.mutate(undefined, {
            onSuccess: () => {
              setShowDeactivate(false)
              setStatus('INACTIVE')
              setSubmitMessage(um.deactivated)
            },
            onError: (error) => {
              setSubmitMessage(saveErrorText(error, feedback))
            },
          })
        }}
      />
    </div>
  )
}
