/** T-4821 (tenant-defined roles 3/3) — the user page, read only: the custom roles the user holds through the groups
 *  they are a member of ("Custom roles from groups: HR clerk (HR clerks)"), next to the built-in roles. A user holds a
 *  custom role by membership of the group bound to it, so there is nothing to tick here. */
import { useQuery } from '@tanstack/react-query'
import { customRolesApi } from '@/api/customRoles'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { Role } from '@/types/api'
import { customRoleMessages, fillCustomRole } from './customRolesMessages'

interface GroupName { id: string; label: string }

export default function UserCustomRolesLine(props: { groupIds: string[]; roles: Role[]; groups: GroupName[] }) {
  const m = customRoleMessages[useUiLocale()]
  const keys = useTenantScopedQueryKeys().admin
  const custom = useQuery({ queryKey: keys.customRoles(), queryFn: () => customRolesApi.list() })
  const customNames = new Set((custom.data?.roles ?? []).map((r) => r.name))
  const held = props.roles
    .filter((r) => r.kind === 'platform_role' && customNames.has(r.name) && r.group_id != null && props.groupIds.includes(r.group_id))
    .map((r) => {
      const group = props.groups.find((g) => g.id === r.group_id)
      return group ? `${r.name} (${group.label})` : r.name
    })
  return (
    <QueryStateBoundary state={custom.isLoading ? 'loading' : 'success'}>
      {custom.isSuccess && (
        <p data-testid="admin-user-custom-roles" style={{ margin: '8px 0 0', fontSize: 'var(--text-sm)' }}>
          {held.length === 0 ? m.userNone : fillCustomRole(m.userLine, { roles: held.join(', ') })}
        </p>
      )}
    </QueryStateBoundary>
  )
}
