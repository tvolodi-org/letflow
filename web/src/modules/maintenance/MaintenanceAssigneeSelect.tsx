/** MaintenanceAssigneeSelect — GH 4801 / REQ-899. The picker of the person who does a work order: the active users
 *  of the tenant (GET /identity/users, the active ones only). A user the server reports as inactive is dropped
 *  here as well. The server checks the chosen user again (assignee_not_found).
 *
 *  REQ-970: the picker is the shared search-and-choose field. The list of the people is not loaded by the
 *  screen, so the picker asks the server as the user types (the route the screen already reads) and says that
 *  the list it shows is partial. The person is shown with the display name first and the user name small.
 *
 *  The person is REQUIRED in the assign dialog (the dialog refuses an order without a person) and OPTIONAL in
 *  the form of a new order (the server takes an order without an assignee). The screen says which it is: a
 *  required field carries the mark of a required field and no cross (another value replaces the old one), an
 *  optional one carries the cross and a clear answer empties it.
 *
 *  The word of the empty field (the design of 1 Jan 2027): a field that chooses a PERSON says what it
 *  searches. The person here is an account of the tenant, so the second word of the search is the login. */
import { useIntl } from 'react-intl'
import { useAdminUsers } from '@/hooks/useAdminUsers'
import { RefPicker } from '@/components/ui/RefPicker'
import type { User } from '@/types/api'
import { usePeopleLoader } from './maintenancePickers'

export const ASSIGNEE_PAGE_SIZE = 200

const FILTERS = { search: '', status: 'active', page_size: ASSIGNEE_PAGE_SIZE } as const

/** The name a person shows under: the display name, else the user name. */
export const userLabel = (u: Pick<User, 'display_name' | 'username'>) =>
  u.display_name !== '' ? u.display_name : u.username

/** The active users the picker lists. */
export function useAssignees() {
  const query = useAdminUsers(FILTERS)
  const users = (query.data?.items ?? []).filter((u) => u.status === 'active')
  return { users, isError: query.isError, isPending: query.isPending }
}

export function MaintenanceAssigneeSelect(props: {
  value: string
  onChange: (userId: string) => void
  error?: string
  /** The screen needs a person: the field carries the mark of a required field and no cross. */
  required?: boolean
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  // The person the field holds is read by its id when the list does not hold them (retired, or past the page
  // of 200): the field names the person, never an id (the design of the pick: a value that is no longer in
  // the list stays visible by its name).
  const loader = usePeopleLoader(props.value, t('maintenance.orders.userUnknown'))
  return (
    <RefPicker
      name="assignee_user_id"
      data-testid="maintenance-assignee"
      label={t('maintenance.orders.assigneeLabel')}
      placeholder={t('maintenance.orders.assigneeSearch')}
      width="l"
      value={props.value === '' ? null : props.value}
      loadOptions={loader}
      error={props.error}
      required={props.required}
      onChange={(v) => props.onChange(v ?? '')}
    />
  )
}
