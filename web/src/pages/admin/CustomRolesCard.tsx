/** T-4821 (tenant-defined roles 3/3, owner decision 15 Dec 2026, standard RBAC) — Users and groups: the tenant
 *  administrator defines roles of the company: a name and the permissions it carries (checkboxes of the closed
 *  `grantable` list, grouped by module). A group is then bound to the role on the group screen and every member of the
 *  group holds it. Create, edit (the PUT replaces the whole list) and delete (with the choice to unbind the groups).
 *  Mounted only for `UsersGroupsRolesManage`; the server decides again. States: loading, load error (retry), empty,
 *  list, form (create / edit), saving, save error (one readable text per refusal code), saved. */
import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { customRolesApi, type CustomRole } from '@/api/customRoles'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { Field } from '@/components/ui/Field'
import { FormActions } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { customRoleErrorText, customRoleMessages, fillCustomRole } from './customRolesMessages'
import { roleGrantPermissionLabels, roleGrantPermissionNotes } from './roleGrantMessages'

type Form = { mode: 'create' } | { mode: 'edit'; name: string }

export default function CustomRolesCard() {
  const uiLocale = useUiLocale()
  const m = customRoleMessages[uiLocale]
  const labels = roleGrantPermissionLabels[uiLocale]
  const notes = roleGrantPermissionNotes[uiLocale]
  const qc = useQueryClient()
  const keys = useTenantScopedQueryKeys().admin
  const listKey = keys.customRoles()
  const grantableKey = [...listKey, 'grantable']

  const [form, setForm] = useState<Form | null>(null)
  const [name, setName] = useState('')
  const [picked, setPicked] = useState<string[]>([])
  const [message, setMessage] = useState<{ tone: 'success' | 'danger'; text: string } | null>(null)
  const [pendingDelete, setPendingDelete] = useState<CustomRole | null>(null)
  const [deleteError, setDeleteError] = useState<string | null>(null)

  const list = useQuery({ queryKey: listKey, queryFn: () => customRolesApi.list() })
  const grantableQuery = useQuery({ queryKey: grantableKey, queryFn: () => customRolesApi.grantable() })
  const roles = list.data?.roles ?? []
  const grantable = grantableQuery.data?.grantable ?? []
  const modules = Array.from(new Set(grantable.map((g) => g.module)))
  const labelOf = (id: string) => labels[id] ?? id

  const refresh = () => {
    void qc.invalidateQueries({ queryKey: listKey })
    // a bound group changes the roles of the groups screen and of the user page
    void qc.invalidateQueries({ queryKey: keys.roles() })
  }

  const closeForm = () => {
    setForm(null)
    setName('')
    setPicked([])
  }

  const save = useMutation({
    mutationFn: () =>
      form?.mode === 'edit'
        ? customRolesApi.update(form.name, picked)
        : customRolesApi.create(name.trim(), picked),
    onSuccess: () => {
      closeForm()
      setMessage({ tone: 'success', text: m.saved })
      refresh()
    },
    onError: (error) => setMessage({ tone: 'danger', text: customRoleErrorText(m, error, labels) }),
  })

  const remove = useMutation({
    mutationFn: (unbind: boolean) => customRolesApi.remove((pendingDelete as CustomRole).name, unbind),
    onSuccess: () => {
      setPendingDelete(null)
      setDeleteError(null)
      setMessage({ tone: 'success', text: m.deleted })
      refresh()
    },
    onError: (error) => setDeleteError(customRoleErrorText(m, error, labels)),
  })

  const openCreate = () => {
    setMessage(null)
    setName('')
    setPicked([])
    setForm({ mode: 'create' })
  }
  const openEdit = (role: CustomRole) => {
    setMessage(null)
    setPicked(role.permissions)
    setForm({ mode: 'edit', name: role.name })
  }
  const toggle = (id: string, on: boolean) =>
    setPicked((prev) => (on ? (prev.includes(id) ? prev : [...prev, id]) : prev.filter((p) => p !== id)))

  const bound = pendingDelete !== null && pendingDelete.bound_groups > 0
  const canSave = form !== null && (form.mode === 'edit' || name.trim() !== '')

  return (
    <section className="lf-card lf-grant-card" aria-labelledby="custom-roles-title" data-testid="custom-roles-card">
      <h3 id="custom-roles-title">{m.title}</h3>
      <p>{m.lede}</p>
      <p data-testid="custom-roles-hr-scope">{m.hrScope}</p>
      <QueryStateBoundary state={list.isLoading ? 'loading' : 'success'}>
        {list.isError && (
          <Banner
            tone="danger"
            action={<Button variant="secondary" size="sm" onClick={() => void list.refetch()}>{m.retry}</Button>}
          >
            {m.loadError}
          </Banner>
        )}
        {list.isSuccess && (
          <div className="lf-grant-card__body">
            {message && <Banner tone={message.tone}>{message.text}</Banner>}
            {form === null && (
              <Button variant="secondary" size="md" data-testid="custom-role-new" onClick={openCreate}>
                {m.create}
              </Button>
            )}
            {form === null && roles.length === 0 && <p data-testid="custom-roles-empty">{m.empty}</p>}
            {form === null && roles.length > 0 && (
              <ul className="lf-grant-card__permissions" data-testid="custom-roles-list">
                {roles.map((role) => (
                  <li key={role.name} data-testid={`custom-role-${role.name}`}>
                    <strong>{role.name}</strong>{' — '}
                    <span data-testid={`custom-role-permissions-${role.name}`}>
                      {role.permissions.length === 0 ? m.noPermissions : role.permissions.map(labelOf).join(', ')}
                    </span>{' · '}
                    <span>{fillCustomRole(m.groupsCount, { n: role.bound_groups })}</span>{' '}
                    <Button variant="secondary" size="sm" data-testid={`custom-role-edit-${role.name}`} onClick={() => openEdit(role)}>
                      {m.edit}
                    </Button>{' '}
                    <Button
                      variant="danger"
                      size="sm"
                      data-testid={`custom-role-delete-${role.name}`}
                      onClick={() => { setDeleteError(null); setPendingDelete(role) }}
                    >
                      {m.delete}
                    </Button>
                  </li>
                ))}
              </ul>
            )}
            {form !== null && (
              <div className="lf-grant-card__body" data-testid="custom-role-form">
                <h4>{form.mode === 'edit' ? fillCustomRole(m.editTitle, { name: form.name }) : m.createTitle}</h4>
                {form.mode === 'create' && (
                  <Field label={m.nameLabel} width="m">
                    <input
                      name="custom-role-name"
                      data-testid="custom-role-name"
                      value={name}
                      maxLength={64}
                      onChange={(event) => setName(event.target.value)}
                    />
                  </Field>
                )}
                <p data-testid="custom-role-exactly">{m.exactly}</p>
                {grantableQuery.isError && <Banner tone="danger">{m.loadError}</Banner>}
                <div className="lf-grant-card__permissions" role="group" aria-label={m.permissionsLabel} data-testid="custom-role-permissions">
                  {modules.map((module) => (
                    <div key={module} className="lf-grant-card__permission" data-testid={`custom-role-module-${module}`}>
                      <span className="lf-form__title">{module}</span>
                      {grantable.filter((g) => g.module === module).map((g) => (
                        <div key={g.id}>
                          <Checkbox
                            data-testid={`custom-grant-${g.id}`}
                            label={labelOf(g.id)}
                            checked={picked.includes(g.id)}
                            onChange={(on) => toggle(g.id, on)}
                          />
                          {notes[g.id] && <p className="lf-grant-card__note">{notes[g.id]}</p>}
                        </div>
                      ))}
                    </div>
                  ))}
                </div>
                <FormActions
                  dirty
                  saving={save.isPending}
                  primary={
                    <Button
                      variant="primary"
                      size="md"
                      loading={save.isPending}
                      disabled={!canSave}
                      data-testid="custom-role-save"
                      onClick={() => { setMessage(null); save.mutate() }}
                    >
                      {m.save}
                    </Button>
                  }
                  secondary={<Button variant="secondary" size="md" onClick={closeForm}>{m.cancel}</Button>}
                />
              </div>
            )}
          </div>
        )}
      </QueryStateBoundary>
      <ConfirmDialog
        open={pendingDelete !== null}
        title={m.deleteTitle}
        body={
          pendingDelete === null
            ? ''
            : fillCustomRole(bound ? m.deleteBound : m.deleteConfirm, { name: pendingDelete.name, n: pendingDelete.bound_groups })
        }
        confirmText={bound ? m.deleteUnbind : m.delete}
        cancelText={m.cancel}
        confirmVariant="danger"
        isLoading={remove.isPending}
        error={deleteError}
        onConfirm={() => remove.mutate(bound)}
        onCancel={() => { setPendingDelete(null); setDeleteError(null) }}
      />
    </section>
  )
}
