/** T-4821 (tenant-defined roles 3/3) — the role of a group: the picker lists the built-in roles the tenant may grant
 *  and the tenant's custom roles (shown by their stored name); binding goes through the existing role routes
 *  (`POST /roles`, and `POST /roles/:id/rebind` when another group holds the name). A user holds the role by being a
 *  member of the group. A role is bound to ONE group (the name is unique), so "unbind" is moving it or deleting the
 *  role with the unbind choice in the custom roles card. Mounted in the members dialog of a group for
 *  `UsersGroupsRolesManage`; the server decides again. */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { customRolesApi } from '@/api/customRoles'
import { rolesApi } from '@/api/identity'
import { roleGrantsApi } from '@/api/roleGrants'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { roleLabel } from '@/auth/access'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { Role } from '@/types/api'
import { customRoleMessages } from './customRolesMessages'

export default function GroupRoleBinding({ groupId, roles }: { groupId: string; roles: Role[] }) {
  const uiLocale = useUiLocale()
  const m = customRoleMessages[uiLocale]
  const qc = useQueryClient()
  const keys = useTenantScopedQueryKeys().admin
  const [picked, setPicked] = useState('')
  const [moveFrom, setMoveFrom] = useState<Role | null>(null)
  const [message, setMessage] = useState<{ tone: 'success' | 'danger'; text: string } | null>(null)

  const custom = useQuery({ queryKey: keys.customRoles(), queryFn: () => customRolesApi.list() })
  const grants = useQuery({ queryKey: keys.roleGrants(), queryFn: () => roleGrantsApi.get() })
  const heldHere = new Set(
    roles.filter((r) => r.kind === 'platform_role' && r.group_id === groupId).map((r) => r.name),
  )
  const names = [
    ...Object.keys(grants.data?.grantable ?? {}),
    ...(custom.data?.roles ?? []).map((r) => r.name),
  ].filter((n, i, all) => all.indexOf(n) === i && !heldHere.has(n))

  const done = () => {
    setPicked('')
    setMoveFrom(null)
    setMessage({ tone: 'success', text: m.bindDone })
    void qc.invalidateQueries({ queryKey: keys.roles() })
    void qc.invalidateQueries({ queryKey: keys.customRoles() })
    void qc.invalidateQueries({ queryKey: keys.groups() })
  }

  const bind = useMutation({
    mutationFn: () => rolesApi.bind(picked, groupId),
    onSuccess: done,
    onError: (error) => {
      const code = (error as { details?: { detail?: string } })?.details?.detail
      const existing = roles.find((r) => r.name === picked && r.kind === 'platform_role')
      if (code === 'role_already_bound' && existing) {
        setMoveFrom(existing)
        setMessage(null)
      } else {
        setMessage({ tone: 'danger', text: m.bindError })
      }
    },
  })

  const move = useMutation({
    mutationFn: () => rolesApi.rebind((moveFrom as Role).id, groupId, 'moved from the groups screen'),
    onSuccess: done,
    onError: () => setMessage({ tone: 'danger', text: m.bindError }),
  })

  return (
    <div className="lf-groups__stack" data-testid="group-role-binding">
      <h4>{m.bindTitle}</h4>
      <QueryStateBoundary state={custom.isLoading || grants.isLoading ? 'loading' : 'success'}>
      <Select
        name="group-role-pick"
        label={m.bindPick}
        width="m"
        value={picked}
        placeholder={m.bindPlaceholder}
        options={names.map((n) => ({ value: n, label: roleLabel(n, uiLocale) }))}
        onChange={(v) => { setPicked(v); setMoveFrom(null); setMessage(null) }}
      />
      {message && <Banner tone={message.tone}>{message.text}</Banner>}
      {moveFrom && (
        <Banner tone="warning" action={
          <Button variant="secondary" size="sm" loading={move.isPending} data-testid="group-role-move" onClick={() => move.mutate()}>
            {m.bindMoveAction}
          </Button>
        }>
          {m.bindMoveText}
        </Banner>
      )}
      <div>
        {/* Outlined: the one filled button of the members dialog is "Add selected" (rule 28). */}
        <Button
          variant="secondary"
          size="md"
          loading={bind.isPending}
          disabled={picked === ''}
          data-testid="group-role-bind"
          onClick={() => bind.mutate()}
        >
          {m.bindAction}
        </Button>
      </div>
      </QueryStateBoundary>
    </div>
  )
}
