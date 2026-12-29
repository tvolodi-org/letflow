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
import { roleLabel } from '@/auth/access'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { FormActions } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { Select } from '@/components/ui/Select'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { roleGrantMessages, roleGrantPermissionLabels, roleGrantPermissionNotes } from './roleGrantMessages'

export default function RolePermissionsCard() {
  const uiLocale = useUiLocale()
  const m = roleGrantMessages[uiLocale]
  const permissionLabels = roleGrantPermissionLabels[uiLocale]
  const permissionNotes = roleGrantPermissionNotes[uiLocale]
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
            options={roles.map((r) => ({ value: r, label: roleLabel(r, uiLocale) }))}
            onChange={pickRole}
          />
          {currentRole !== null && grantablePermissions.length === 0 && <p>{m.empty}</p>}
          {grantablePermissions.length > 0 && (
            <div
              className="lf-grant-card__permissions"
              role="group"
              aria-labelledby="role-grant-permissions-label"
              data-testid="role-grant-permissions"
            >
              <span className="lf-form__title" id="role-grant-permissions-label">
                {m.permission}
              </span>
              {grantablePermissions.map((permission) => (
                <div key={permission} className="lf-grant-card__permission">
                  <Checkbox
                    data-testid={`grant-${permission}`}
                    label={permissionLabels[permission] ?? permission}
                    checked={current.includes(permission)}
                    onChange={(on) => toggle(permission, on)}
                  />
                  {permissionNotes[permission] && (
                    <p className="lf-grant-card__note" data-testid={`grant-note-${permission}`}>
                      {permissionNotes[permission]}
                    </p>
                  )}
                </div>
              ))}
            </div>
          )}
          {save.isError && <Banner tone="danger">{m.saveError}</Banner>}
          {saved && !save.isError && <Banner tone="success">{m.saved}</Banner>}
          <FormActions
            dirty={draft !== null}
            saving={save.isPending}
            primary={
              <Button
                // Rule 28: filled only while there is something to save; "New group" is the page's filled button.
                variant={draft === null ? 'secondary' : 'primary'}
                size="md"
                loading={save.isPending}
                disabled={draft === null || currentRole === null}
                data-testid="role-grant-save"
                onClick={() => save.mutate(current)}
              >
                {m.save}
              </Button>
            }
          />
        </div>
      )}
      </QueryStateBoundary>
    </section>
  )
}
