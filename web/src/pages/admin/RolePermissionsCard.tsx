/** T-4555 (owner D-276 point 1, 14 Dec 2026) — Users and groups: the tenant administrator grants a permission to a
 *  ROLE. Every user who holds that role gets it — the normal model of the product, and the way the HR module works
 *  since T-4555 (the Chief HR Officer list is gone).
 *  The administrator picks a role, ticks its permissions and saves; the save sends the FULL list of that role (the PUT
 *  replaces it). Mounted only for `UsersGroupsRolesManage`; the server decides again. States: loading, load error
 *  (retry), default, saving, save error, saved. */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { roleGrantsApi } from '@/api/roleGrants'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { roleGrantMessages } from './roleGrantMessages'

/** The roles of the closed set of `Authorization.grantable/0`, in the order the server sends them. */
const ROLE_LABELS: Record<string, string> = {
  TENANT_ADMIN: 'Tenant administrator',
  TENANT_AUDITOR: 'Tenant auditor',
  STOREKEEPER: 'Storekeeper',
  PROCESS_DESIGNER: 'Process designer',
  PROCESS_OPERATOR: 'Process operator',
  TASK_WORKER: 'Task worker',
}

/** The permissions a tenant may switch on, in plain words. An unknown atom shows as itself. */
const PERMISSION_LABELS: Record<string, string> = {
  AssetsRead: 'Read the asset register, movements and documents',
  AssetsPost: 'Post asset documents',
  HrAccess: 'Work with HR: employee cards, orders and time sheets',
  HrOrdersSignRead: 'Read the HR orders waiting for signature',
}

export default function RolePermissionsCard() {
  const m = roleGrantMessages[useUiLocale()]
  const qc = useQueryClient()
  const key = useTenantScopedQueryKeys().admin.roleGrants()
  const [role, setRole] = useState<string | null>(null)
  const [draft, setDraft] = useState<string[] | null>(null)
  const [saved, setSaved] = useState(false)

  const query = useQuery({ queryKey: key, queryFn: () => roleGrantsApi.get() })
  const grantable = query.data?.grantable ?? {}
  const stored = query.data?.roles ?? {}
  const roles = Object.keys(grantable)
  const currentRole = role ?? roles[0] ?? null
  const storedPermissions = currentRole ? stored[currentRole] ?? [] : []
  const current = draft ?? storedPermissions
  const grantablePermissions = currentRole ? grantable[currentRole] ?? [] : []

  const save = useMutation({
    mutationFn: (list: string[]) => roleGrantsApi.putRole(currentRole as string, list),
    onSuccess: () => {
      setDraft(null)
      setSaved(true)
      void qc.invalidateQueries({ queryKey: key })
    },
  })

  const toggle = (permission: string, on: boolean) => {
    setSaved(false)
    const next = grantablePermissions.filter((p) => (p === permission ? on : current.includes(p)))
    setDraft(next)
  }

  const pickRole = (next: string) => {
    setRole(next || null)
    setDraft(null)
    setSaved(false)
  }

  return (
    <section
      className="lf-card lf-grant-card"
      aria-labelledby="role-grant-title"
      data-testid="role-grant-card"
    >
      <h3 id="role-grant-title">{m.title}</h3>
      <p>{m.lede}</p>
      <QueryStateBoundary state={query.isLoading ? 'loading' : 'success'}>
      {query.isError && (
        <Banner
          tone="danger"
          action={<Button variant="secondary" size="sm" onClick={() => void query.refetch()}>{m.retry}</Button>}
        >
          {m.loadError}
        </Banner>
      )}
      {query.isSuccess && (
        <div className="lf-grant-card__body">
          <Select
            name="role-grant-role"
            label={m.role}
            width="m"
            value={currentRole ?? ''}
            placeholder={m.rolePlaceholder}
            options={roles.map((r) => ({ value: r, label: ROLE_LABELS[r] ?? r }))}
            onChange={pickRole}
          />
          {currentRole !== null && grantablePermissions.length === 0 && <p>{m.empty}</p>}
          {grantablePermissions.map((permission) => (
            <Checkbox
              key={permission}
              data-testid={`grant-${permission}`}
              label={PERMISSION_LABELS[permission] ?? permission}
              checked={current.includes(permission)}
              onChange={(on) => toggle(permission, on)}
            />
          ))}
          {save.isError && <Banner tone="danger">{m.saveError}</Banner>}
          {saved && !save.isError && <Banner tone="success">{m.saved}</Banner>}
          <Button
            variant="primary"
            size="md"
            loading={save.isPending}
            disabled={draft === null || currentRole === null}
            onClick={() => save.mutate(current)}
          >
            {m.save}
          </Button>
        </div>
      )}
      </QueryStateBoundary>
    </section>
  )
}
