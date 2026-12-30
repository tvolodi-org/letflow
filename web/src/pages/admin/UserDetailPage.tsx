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
import { Checkbox } from '@/components/ui/Checkbox'
import { Field } from '@/components/ui/Field'
import { FormSection } from '@/components/ui/FormSection'
import { PageHeader } from '@/components/ui/PageHeader'
import { ChevronDown } from 'lucide-react'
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
  const [submitMessage, setSubmitMessage] = useState<{ tone: 'success' | 'danger'; text: string } | null>(null)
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
      <div className="lf-users">
        <PageHeader pageType="form" title={um.detailTitle} />
        <p>{um.noPermission}</p>
      </div>
    )
  }

  return (
    <div className="lf-users">
      <PageHeader
        pageType="form"
        // The page of one user is titled with the person (the stored name, not the unsaved edit); the user name,
        // which cannot be changed, stands below it as text.
        title={userQuery.data?.display_name || um.detailTitle}
        lede={userQuery.data && <span className="mono" data-testid="admin-user-username">{userQuery.data.username ?? ''}</span>}
        actions={<Button variant="ghost" onClick={() => navigate('/admin/users')}>{um.back}</Button>}
      />

      <QueryStateBoundary
        state={(userQuery.isLoading ? 'loading' : userQuery.isError ? classifyError(userQuery.error) : 'success') as RendererState}
        onRetry={() => { void userQuery.refetch() }}
        columns={[{ widthPercent: 50 }, { widthPercent: 50 }]}
      >
      {userQuery.data && (
        <section className="lf-card">
          <div className="lf-card__body">
            <form
              className="lf-form"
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
                    onSuccess: () => setSubmitMessage({ tone: 'success', text: um.saved }),
                    onError: (error) => setSubmitMessage({ tone: 'danger', text: saveErrorText(error, feedback) }),
                  },
                )
              }}
            >
              <div className="lf-form__row">
                {/* The label names the control (htmlFor/id) and does not wrap it: a browser robot
                    looks a field up by the text of its label, and a label that wraps the select
                    reads the option texts with it ("StatusACTIVEINACTIVE"), so the lookup by the
                    label never resolved (BP-TENANT-ADMIN-06, T-4935). */}
                <Field label={um.status} width="s" trailing={<ChevronDown className="lf-icon lf-control__chev" aria-hidden="true" />}>
                  <select value={status} onChange={(event) => setStatus(event.target.value as 'ACTIVE' | 'INACTIVE')} data-testid="admin-user-status">
                    <option value="ACTIVE">{um.active}</option>
                    <option value="INACTIVE">{um.inactive}</option>
                  </select>
                </Field>
              </div>
              <div className="lf-form__row">
                <Field label={um.displayName} width="l">
                  <input value={displayName} onChange={(event) => setDisplayName(event.target.value)} data-testid="admin-user-display-name" />
                </Field>
                <Field label={um.email} width="l">
                  <input type="email" value={email} onChange={(event) => setEmail(event.target.value)} data-testid="admin-user-email" />
                </Field>
              </div>

              <FormSection title={um.roleAssignments}>
                <div className="lf-users__checks">
                  {(rolesQuery.data?.items ?? []).map((role) => (
                    <Checkbox
                      key={role.id}
                      checked={selectedRoleIds.includes(role.id)}
                      onChange={(checked) => setSelectedRoleIds((prev) => (checked ? [...prev, role.id] : prev.filter((id) => id !== role.id)))}
                      label={
                        <>
                          {roleLabel(role.name, uiLocale)}
                          {roleDescription(role.name, uiLocale) && (
                            <span className="lf-muted lf-users__desc">{roleDescription(role.name, uiLocale)}</span>
                          )}
                        </>
                      }
                    />
                  ))}
                </div>
                <UserCustomRolesLine
                  groupIds={userQuery.data.group_ids ?? []}
                  roles={rolesQuery.data?.items ?? []}
                  groups={(groupsQuery.data?.items ?? []).map((g) => ({ id: g.group_id ?? g.id, label: g.display_name || g.name }))}
                />
              </FormSection>

              <FormSection title={um.groupMemberships}>
                <div className="lf-users__checks">
                  {(groupsQuery.data?.items ?? []).map((group) => {
                    const gid = group.group_id ?? group.id
                    return (
                      <Checkbox
                        key={gid}
                        checked={selectedGroupIds.includes(gid)}
                        onChange={(checked) => setSelectedGroupIds((prev) => (checked ? [...prev, gid] : prev.filter((id) => id !== gid)))}
                        label={group.display_name || group.name}
                      />
                    )
                  })}
                </div>
              </FormSection>

              <div className="lf-users__checks">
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

              {submitMessage && (
                <div data-testid="admin-user-submit-message">
                  <Banner tone={submitMessage.tone}>{submitMessage.text}</Banner>
                </div>
              )}

              <div className="lf-form__actions">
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
                    <Button variant="danger" size="md" onClick={() => setShowDeactivate(true)}>
                      {um.deactivate}
                    </Button>
                  </span>
                )}
              </div>
            </form>
          </div>
        </section>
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
              setSubmitMessage({ tone: 'success', text: um.deactivated })
            },
            onError: (error) => {
              setSubmitMessage({ tone: 'danger', text: saveErrorText(error, feedback) })
            },
          })
        }}
      />
    </div>
  )
}
