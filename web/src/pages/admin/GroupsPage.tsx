import { useMemo, useState } from 'react'
import { P, ROLES, TENANT_ADMIN_ROLE, useAccess } from '@/auth/access'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { groupsApi, rolesApi, usersApi } from '@/api/identity'
import { roleLabel } from '@/auth/access'
import { useDebounce } from '@/hooks/useDebounce'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useGlossary } from '@/i18n/glossary'
import { useFeedbackMessages } from '@/components/ui/feedbackMessages'
import { saveErrorText } from '@/utils/saveError'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import type { Group, GroupMember, Role, User } from '@/types/api'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { PageHeader } from '@/components/ui/PageHeader'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { getRetryAfterSeconds } from '@/utils/getRetryAfterSeconds'
import { deferClickState } from '@/utils/deferClickState'
import RolePermissionsCard from './RolePermissionsCard'
import CustomRolesCard from './CustomRolesCard'
import GroupRoleBinding from './GroupRoleBinding'
import { fillGroups, groupsMessages } from './groupsMessages'

type GroupRow = Group & {
  group_id?: string
  // is_system and member_count are not emitted by group_map/1 (ISS-0811) -- do not rely on them
}

function groupId(group: GroupRow): string {
  return group.group_id ?? group.id ?? ''
}

function groupTitle(group: GroupRow, unnamed: string): string {
  return group.display_name?.trim() || group.name || groupId(group) || unnamed
}

function rolesOfGroup(roles: Role[], id: string): Role[] {
  return roles.filter((r) => r.kind === 'platform_role' && r.group_id != null && r.group_id === id)
}

// A group that gives a built-in role (by NAME: a tenant-defined role is bound with kind 'platform_role' too).
function givesBuiltInRole(roles: Role[], id: string): boolean {
  return rolesOfGroup(roles, id).some((r) => (ROLES as readonly string[]).includes(r.name))
}

function userId(user: User): string {
  return user.id ?? user.user_id ?? ''
}

function errorCode(err: unknown): string | null {
  const e = err as { code?: unknown; body?: { code?: unknown; error?: { code?: unknown } } } | null
  const c = e?.code ?? e?.body?.code ?? e?.body?.error?.code
  return typeof c === 'string' ? c : null
}

function isLastAdminRefusal(err: unknown): boolean {
  const status = (err as { status?: unknown } | null)?.status
  const code = errorCode(err)
  return status === 409 && (code === 'last_tenant_wide_admin' || code === 'last_interactive_tenant_wide_admin')
}

export default function GroupsPage() {
  const canManage = useAccess().can(P.UsersGroupsRolesManage)
  const qc = useQueryClient()
  const tenantKeys = useTenantScopedQueryKeys()
  const [creating, setCreating] = useState(false)
  const [form, setForm] = useState({ name: '', display_name: '', description: '' })
  const [createError, setCreateError] = useState<string | null>(null)
  const [activeGroup, setActiveGroup] = useState<GroupRow | null>(null)
  const [pendingDelete, setPendingDelete] = useState<GroupRow | null>(null)
  const [pendingRemove, setPendingRemove] = useState<{ groupId: string; member: GroupMember } | null>(null)
  const uiLocale = useUiLocale()
  const gm = groupsMessages[uiLocale]
  // The words the platform shares (Save, Cancel, Close, Delete, the group terms) come from the glossary.
  const words = useGlossary(uiLocale)
  const feedback = useFeedbackMessages()
  const [search, setSearch] = useState('')
  const searchApplied = useDebounce(search.trim(), 300)
  // The ticked people, kept as records: a new search must not take a ticked person off the screen (T-5431).
  const [selected, setSelected] = useState<User[]>([])
  const [adding, setAdding] = useState(false)
  const [addResult, setAddResult] = useState<{ ok: number; failed: string[] } | null>(null)
  const [actionError, setActionError] = useState<string | null>(null)

  const { data, isLoading, isError, error, refetch } = useQuery({
    queryKey: tenantKeys.admin.groups(),
    queryFn: () => groupsApi.list(),
  })

  const groups = useMemo(() => (data?.items ?? []) as GroupRow[], [data?.items])
  const activeGroupId = groupId(activeGroup ?? ({} as GroupRow))
  const rendererState: RendererState = isLoading ? 'loading' : isError ? classifyError(error) : 'success'

  const { data: membersPage } = useQuery({
    queryKey: tenantKeys.admin.groupMembers(activeGroupId),
    queryFn: () => groupsApi.members(activeGroupId),
    enabled: Boolean(activeGroup),
  })

  const members = useMemo(() => membersPage?.items ?? [], [membersPage?.items])

  // ISS-0816/ISS-0828: @default_page_size 50 applies to members. When next_cursor is set
  // the group has >50 members and the current-members list is incomplete.
  const membersListTruncated = Boolean(membersPage?.next_cursor)

  // T-1610: the user picker is a search result (50 per page), not the first 200 users.
  const { data: users } = useQuery({
    queryKey: tenantKeys.admin.users({ search: searchApplied || undefined, page_size: 50 }),
    queryFn: () => usersApi.list({ search: searchApplied || undefined, page_size: 50 }),
    enabled: Boolean(activeGroup),
  })
  const moreUsersMatch = Boolean(users?.next_cursor)

  // T-1610: the roles list tells which group gives which role (Roles column, last-administrator warning).
  const { data: rolesData } = useQuery({
    queryKey: tenantKeys.admin.roles(),
    queryFn: () => rolesApi.list(),
  })
  const roles = useMemo(() => (rolesData?.items ?? []) as Role[], [rolesData?.items])

  const createGroup = useMutation({
    mutationFn: (body: typeof form) => groupsApi.create(body),
    onSuccess: () => {
      qc.invalidateQueries({ queryKey: tenantKeys.admin.groups() })
      setCreating(false)
      setForm({ name: '', display_name: '', description: '' })
    },
    onError: (err: unknown) => setCreateError(saveErrorText(err, feedback)),
  })

  const removeMember = useMutation({
    mutationFn: ({ groupId: id, userId }: { groupId: string; userId: string }) => groupsApi.removeMembers(id, userId),
    onSuccess: () => {
      setActionError(null)
      if (activeGroup) {
        qc.invalidateQueries({ queryKey: tenantKeys.admin.groups() })
        qc.invalidateQueries({ queryKey: tenantKeys.admin.groupMembers(groupId(activeGroup)) })
      }
    },
    // T-1610: a 409 used to be silent.
    onError: (err: unknown) => setActionError(isLastAdminRefusal(err) ? gm.removeRefused : saveErrorText(err, feedback)),
  })

  const deleteGroup = useMutation({
    mutationFn: (id: string) => groupsApi.delete(id),
    onSuccess: () => {
      setActionError(null)
      qc.invalidateQueries({ queryKey: tenantKeys.admin.groups() })
    },
    onError: (err: unknown) => setActionError(isLastAdminRefusal(err) ? gm.deleteRefused : saveErrorText(err, feedback)),
  })

  // The administrators group: the group bound to the tenant-administrator platform role. A UI hint only; the server 409
  // (last_tenant_wide_admin) stays the authority, token-owner administrators being invisible here.
  const adminGroupId = useMemo(
    () => roles.find((r) => r.name === TENANT_ADMIN_ROLE && r.kind === 'platform_role')?.group_id ?? null,
    [roles],
  )
  const activeMembers = members.filter((m) => m.status === 'active')
  const isLastAdminHint = (id: string, member: GroupMember): boolean =>
    adminGroupId != null &&
    id === adminGroupId &&
    !membersListTruncated &&
    member.status === 'active' &&
    activeMembers.length === 1

  // ISS-0899 follow-up (freeze confirmed empirically -- see this fix's
  // handoff/spec header comment): GroupsPage exhibits the identical
  // synchronous-setState-inside-native-click-dispatch freeze first found in
  // ISS-0662 (EntityCrudPage/DataTable), ISS-0737 (DefinitionListPage) and
  // ISS-0739 (InstanceBoardPage) -- deferring every click-triggered setState
  // by one macrotask (deferClickState, see that helper's moduledoc) clears
  // it the same way it did there.
  const openCreateGroup = () => {
    deferClickState(() => {
      setCreateError(null)
      setCreating(true)
    })
  }
  const cancelCreateGroup = () => {
    deferClickState(() => setCreating(false))
  }
  const submitCreateGroup = () => {
    deferClickState(() => {
      setCreateError(null)
      createGroup.mutate(form)
    })
  }
  const openManageMembers = (group: GroupRow) => {
    deferClickState(() => setActiveGroup(group))
  }
  const closeManageMembers = () => {
    deferClickState(() => {
      setActiveGroup(null)
      setSelected([])
      setSearch('')
      setAddResult(null)
      setActionError(null)
    })
  }
  // T-1610 bulk add: one existing idempotent POST per user, sequentially; one failure must not stop the rest.
  const submitAddSelected = (id: string) => {
    const ids = selected.map(userId)
    if (ids.length === 0 || adding) return
    deferClickState(() => {
      void (async () => {
        setAdding(true)
        const failed: string[] = []
        let ok = 0
        for (const uid of ids) {
          try {
            await groupsApi.addMember(id, uid)
            ok += 1
          } catch {
            failed.push(uid)
          }
        }
        setAdding(false)
        setAddResult({ ok, failed })
        setSelected((prev) => prev.filter((u) => failed.includes(userId(u))))
        qc.invalidateQueries({ queryKey: tenantKeys.admin.groups() })
        qc.invalidateQueries({ queryKey: tenantKeys.admin.groupMembers(id) })
      })()
    })
  }
  const submitRemoveMember = (id: string, member: GroupMember) => {
    if (isLastAdminHint(id, member)) {
      deferClickState(() => setPendingRemove({ groupId: id, member }))
      return
    }
    deferClickState(() => removeMember.mutate({ groupId: id, userId: member.id }))
  }
  const confirmRemoveAnyway = () => {
    const target = pendingRemove
    deferClickState(() => {
      if (target) removeMember.mutate({ groupId: target.groupId, userId: target.member.id })
      setPendingRemove(null)
    })
  }
  const cancelRemove = () => {
    deferClickState(() => setPendingRemove(null))
  }
  const openDeleteGroup = (group: GroupRow) => {
    deferClickState(() => setPendingDelete(group))
  }
  const cancelDeleteGroup = () => {
    deferClickState(() => setPendingDelete(null))
  }
  const confirmDeleteGroup = (id: string) => {
    deferClickState(() => {
      deleteGroup.mutate(id)
      setPendingDelete(null)
    })
  }
  const toggleSelected = (user: User) =>
    setSelected((prev) =>
      prev.some((u) => userId(u) === userId(user))
        ? prev.filter((u) => userId(u) !== userId(user))
        : [...prev, user],
    )

  const availableUsers = useMemo(() => {
    const list = users?.items ?? []
    const memberIds = new Set(members.map((user) => user.id))
    return list.filter((user) => {
      const id = userId(user)
      return id !== '' && !memberIds.has(id)
    })
  }, [members, users?.items])
  const selectedIds = selected.map(userId)
  const allShownSelected = availableUsers.length > 0 && availableUsers.every((u) => selectedIds.includes(userId(u)))
  // Ticked people the current search does not show stand first, so none is added unseen.
  const shownIds = new Set(availableUsers.map(userId))
  const tickedElsewhere = selected.filter((u) => !shownIds.has(userId(u)))
  const toggleAllShown = () =>
    setSelected((prev) => {
      const others = prev.filter((u) => !shownIds.has(userId(u)))
      return allShownSelected ? others : [...others, ...availableUsers]
    })
  const userNames = (ids: string[]) =>
    ids
      .map((uid) => [...selected, ...(users?.items ?? [])].find((u) => userId(u) === uid)?.display_name ?? uid)
      .join(', ')
  const userCheckbox = (user: User) => (
    <Checkbox
      key={userId(user)}
      checked={selectedIds.includes(userId(user))}
      onChange={() => toggleSelected(user)}
      label={
        <>
          {user.display_name} <span className="lf-muted">{user.email}</span>
          {user.status === 'inactive' && <span className="lf-muted"> ({gm.inactiveTag})</span>}
        </>
      }
    />
  )
  // The label of every field of the create form, in the UI language (T-5107).
  const fieldLabels: Record<'name' | 'display_name' | 'description', string> = {
    name: gm.fieldName,
    display_name: gm.fieldDisplayName,
    description: gm.fieldDescription,
  }

  const columns: DataTableColumn<GroupRow>[] = [
    { id: 'name', header: gm.nameHeader, mono: true, accessor: (g) => g.name },
    { id: 'display_name', header: gm.displayNameHeader, accessor: (g) => groupTitle(g, gm.unnamedGroup) },
    // ISS-0811: Members column removed — group_map/1 does not emit member_count
    {
      id: 'roles',
      header: gm.rolesHeader,
      accessor: (g) => {
        const given = rolesOfGroup(roles, groupId(g))
        return given.length === 0 ? gm.noRoles : given.map((r) => roleLabel(r.name, uiLocale)).join(', ')
      },
    },
    {
      id: 'description',
      header: gm.descriptionHeader,
      accessor: (g) => <span className="lf-muted">{g.description ?? '—'}</span>,
    },
    {
      id: 'actions',
      header: gm.actionsHeader,
      accessor: (g) => {
        return (
          <div className="lf-btn-row">
            {canManage && (
              <Button variant="secondary" size="sm" data-testid={`manage-members-${groupId(g)}`} onClick={() => openManageMembers(g)}>
                {gm.manageMembersButton}
              </Button>
            )}
            {/* ISS-0811: is_system and member_count never sent by group_map/1;
                Delete shown for all groups — backend enforces deletion constraints */}
            {/* T-5122 (GUI audit F27): a group that gives a built-in role is never deleted by the
                server (bound to a role, 409), so it gets no Delete. Roles unknown: fail closed. */}
            {canManage && rolesData && givesBuiltInRole(roles, g.id) && (
              <span className="lf-muted" data-testid={`builtin-group-${g.id}`} title={gm.builtInHint} aria-label={gm.builtInHint}>
                {gm.builtIn}
              </span>
            )}
            {canManage && rolesData && !givesBuiltInRole(roles, g.id) && (
              <Button variant="danger" size="sm" data-testid={`delete-group-${g.id}`} onClick={() => openDeleteGroup(g)}>
                {words['action.delete']}
              </Button>
            )}
          </div>
        )
      },
    },
  ]

  return (
    <div className="lf-groups">
      <PageHeader
        title={words['admin.groups']}
        actions={
          canManage && (
            // Rule 28: one filled button. While the create dialog is open its Save is the filled one.
            <Button variant={creating ? 'secondary' : 'primary'} onClick={openCreateGroup}>
              {gm.newGroup}
            </Button>
          )
        }
      />

      {actionError && !activeGroup && (
        <div data-testid="group-action-error">
          <Banner tone="danger">{actionError}</Banner>
        </div>
      )}

      <QueryStateBoundary
        state={rendererState}
        onRetry={() => { void refetch() }}
        rateLimitRetryAfter={
          rendererState === 'rate-limit' ? getRetryAfterSeconds(error) : undefined
        }
        columns={[{ widthPercent: 20 }, { widthPercent: 25 }, { widthPercent: 15 }, { widthPercent: 25 }, { widthPercent: 15 }]}
      >
      <DataTable
        columns={columns}
        data={groups}
        emptyMessage={gm.noGroups}
      />

      {activeGroup && (
        // Hidden while the last-administrator question lies over it: one dialog at a time takes the keys.
        <Dialog
          open={pendingRemove == null}
          size="l"
          title={gm.manageMembersLabel}
          subtitle={groupTitle(activeGroup, gm.unnamedGroup)}
          confirmText={fillGroups(gm.addSelected, { n: selected.length })}
          confirmDisabled={selected.length === 0}
          isLoading={adding}
          hideCancel
          onConfirm={() => submitAddSelected(activeGroupId)}
          onCancel={closeManageMembers}
        >
          {rolesOfGroup(roles, activeGroupId).length > 0 && (
            <p data-testid="group-gives-roles">
              {fillGroups(gm.givesRole, {
                roles: rolesOfGroup(roles, activeGroupId).map((r) => roleLabel(r.name, uiLocale)).join(', '),
              })}
            </p>
          )}

          {canManage && <GroupRoleBinding groupId={activeGroupId} roles={roles} />}

          <div className="lf-groups__stack">
            <Field label={gm.searchLabel}>
              <input
                type="search"
                value={search}
                placeholder={gm.searchPlaceholder}
                onChange={(event) => setSearch(event.target.value)}
                // Enter in the search box must not press the dialog's "Add selected".
                onKeyDown={(event) => {
                  if (event.key === 'Enter') event.preventDefault()
                }}
              />
            </Field>
            {availableUsers.length === 0 && (
              <p data-testid="user-search-empty" className="lf-muted">
                {(users?.items ?? []).length === 0 ? gm.noMatch : gm.allAlreadyMembers}
              </p>
            )}
            {(availableUsers.length > 0 || tickedElsewhere.length > 0) && (
              <div role="group" aria-label={gm.searchLabel} className="lf-groups__picker">
                {availableUsers.length > 0 && (
                  <Checkbox checked={allShownSelected} onChange={toggleAllShown} label={<strong>{gm.selectAllShown}</strong>} />
                )}
                {tickedElsewhere.map(userCheckbox)}
                {availableUsers.map(userCheckbox)}
              </div>
            )}
            {moreUsersMatch && (
              <p role="note" data-testid="more-users-match-note" className="lf-muted">
                {gm.moreMatch}
              </p>
            )}
            {addResult && (
              <div role="status" data-testid="add-summary">
                <p>{fillGroups(gm.addSummary, { ok: addResult.ok, failed: addResult.failed.length })}</p>
                {addResult.failed.length > 0 && (
                  <Banner tone="warning">{fillGroups(gm.addFailedNames, { names: userNames(addResult.failed) })}</Banner>
                )}
              </div>
            )}
          </div>

          <div className="lf-groups__stack">
            <h4>{gm.currentMembers}</h4>
            {membersListTruncated && (
              <div data-testid="members-list-truncated-warning">
                <Banner tone="warning">{gm.membersTruncated}</Banner>
              </div>
            )}
            {actionError && (
              <div data-testid="group-action-error-dialog">
                <Banner tone="danger">{actionError}</Banner>
              </div>
            )}
            {members.length === 0 ? (
              <p className="lf-muted">{gm.noMembers}</p>
            ) : (
              members.map((user) => (
                <div key={user.id} className="lf-groups__member">
                  <div>
                    <strong>{user.display_name}</strong>
                    <div className="lf-muted">{user.email}</div>
                  </div>
                  <Button variant="danger" size="sm" onClick={() => submitRemoveMember(activeGroupId, user)}>
                    {gm.removeMember}
                  </Button>
                </div>
              ))
            )}
          </div>
        </Dialog>
      )}

      </QueryStateBoundary>

      {canManage && <CustomRolesCard />}
      {canManage && <RolePermissionsCard />}

      <Dialog
        open={creating}
        title={gm.createGroup}
        confirmText={words['action.save']}
        cancelText={words['action.cancel']}
        isLoading={createGroup.isPending}
        error={createError}
        onConfirm={submitCreateGroup}
        onCancel={cancelCreateGroup}
      >
        <div className="lf-groups__stack">
          {(['name', 'display_name', 'description'] as const).map((f) => (
            <Field key={f} label={fieldLabels[f]}>
              <input value={form[f]} onChange={(e) => setForm((p) => ({ ...p, [f]: e.target.value }))} />
            </Field>
          ))}
        </div>
      </Dialog>

      <Dialog
        open={pendingDelete != null}
        title={gm.deleteGroupTitle}
        confirmText={gm.deleteGroup}
        cancelText={words['action.cancel']}
        confirmVariant="danger"
        onConfirm={() => { if (pendingDelete) confirmDeleteGroup(groupId(pendingDelete)) }}
        onCancel={cancelDeleteGroup}
      >
        {pendingDelete && <p>{fillGroups(gm.deleteGroupText, { name: groupTitle(pendingDelete, gm.unnamedGroup) })}</p>}
      </Dialog>

      <Dialog
        open={pendingRemove != null}
        title={gm.lastAdminTitle}
        confirmText={gm.removeAnyway}
        cancelText={words['action.cancel']}
        confirmVariant="danger"
        onConfirm={confirmRemoveAnyway}
        onCancel={cancelRemove}
      >
        <p data-testid="last-admin-warning">{gm.lastAdminText}</p>
      </Dialog>
    </div>
  )
}
