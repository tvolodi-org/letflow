/** WhoPicker — BP-PLATFORM-39 part C. The role Select (text field when the role list cannot be read) and the
 *  person search of the approval route form. Never shows a raw id: a stored person is named by one lookup. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { useAdminRoles } from '@/hooks/useAdminUsers'
import { useApprovalRouteUser, useApprovalRouteUserSearch } from '@/hooks/useApprovalRoutes'

interface RoleProps {
  value: string
  disabled: boolean
  error?: string
  onChange: (v: string) => void
}

export function RolePicker({ value, disabled, error, onChange }: RoleProps) {
  const intl = useIntl()
  const t = (id: string, v?: Record<string, string>) => intl.formatMessage({ id }, v)
  const roles = useAdminRoles()
  if (roles.isError) {
    return (
      <div data-testid="approval-route-role-text">
        <Field label={t('approvalRoutes.role.label')} hint={t('approvalRoutes.role.text.hint')} error={error} width="m" disabled={disabled}>
          <input type="text" value={value} onChange={(e) => onChange(e.target.value)} />
        </Field>
      </div>
    )
  }
  const names = (roles.data?.items ?? []).map((r) => r.name)
  const options = names.map((n) => ({ value: n, label: n }))
  // A stored role that is not in the list stays visible, never silently replaced.
  if (value !== '' && roles.data && !names.includes(value)) {
    options.push({ value, label: t('approvalRoutes.role.notFound', { name: value }) })
  }
  return (
    <div data-testid="approval-route-role">
      <Select
        label={t('approvalRoutes.role.label')}
        width="m"
        options={options}
        value={value}
        placeholder={t('approvalRoutes.role.pick')}
        onChange={onChange}
        disabled={disabled}
        error={error}
      />
    </div>
  )
}

interface PersonProps {
  userId: string
  disabled: boolean
  error?: string
  onChange: (id: string) => void
}

export function PersonPicker({ userId, disabled, error, onChange }: PersonProps) {
  const intl = useIntl()
  const t = (id: string, v?: Record<string, string>) => intl.formatMessage({ id }, v)
  const [search, setSearch] = useState('')
  const [changing, setChanging] = useState(false)
  const stored = useApprovalRouteUser(userId !== '' ? userId : null)
  const found = useApprovalRouteUserSearch(search)
  const items = found.data?.items ?? []

  if (userId !== '' && !changing) {
    const name = stored.data ? stored.data.display_name : stored.isLoading ? '…' : t('approvalRoutes.person.gone')
    return (
      <div data-testid="approval-route-person">
        <p data-testid="approval-route-person-chosen">{t('approvalRoutes.person.chosen', { name })}</p>
        {error && <p className="caption lf-error">{error}</p>}
        <Button variant="ghost" size="sm" type="button" disabled={disabled} onClick={() => setChanging(true)}>
          {t('approvalRoutes.person.change')}
        </Button>
      </div>
    )
  }
  return (
    <div data-testid="approval-route-person">
      <Field label={t('approvalRoutes.person.label')} hint={t('approvalRoutes.person.hint')} error={error} width="m" disabled={disabled}>
        <input type="text" data-testid="approval-route-person-search" value={search} onChange={(e) => setSearch(e.target.value)} />
      </Field>
      {found.isError && <p className="caption lf-faint">{t('approvalRoutes.person.unavailable')}</p>}
      {search.trim().length >= 2 && found.isSuccess && items.length === 0 && (
        <p className="caption lf-faint">{t('approvalRoutes.person.none')}</p>
      )}
      <div className="lf-btn-row">
        {items.map((u) => (
          <Button
            key={u.id}
            variant="secondary"
            size="sm"
            type="button"
            data-testid="approval-route-person-option"
            onClick={() => {
              onChange(u.id)
              setChanging(false)
              setSearch('')
            }}
          >
            {u.display_name} ({u.username})
          </Button>
        ))}
      </div>
      {items.length === 10 && <p className="caption lf-faint">{t('approvalRoutes.person.more')}</p>}
    </div>
  )
}
