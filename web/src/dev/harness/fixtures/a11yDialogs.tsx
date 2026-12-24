/** Harness fixtures of the dialogs that use the shared focus hook (task T-1586). Invented data only. */
import { DeactivateUserDialog } from '@/components/admin/users/DeactivateUserDialog'
import { ConflictResolver } from '@/components/ui/ConflictResolver'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { usersMessages } from '@/pages/admin/usersMessages'
import type { HarnessScreen } from '../types'

const noop = () => undefined

/** The dialog speaks the language of the screen it is opened in (T-5192). */
function DeactivateDialogScreen() {
  const locale = useUiLocale()
  return (
    <DeactivateUserDialog
      open
      displayName="Aigerim Sarsenova"
      isSubmitting={false}
      messages={usersMessages[locale]}
      onCancel={noop}
      onConfirm={noop}
    />
  )
}

export const a11yDialogScreens: HarnessScreen[] = [
  {
    name: 'a11y-deactivate-dialog',
    routes: [],
    render: () => <DeactivateDialogScreen />,
  },
  {
    name: 'a11y-conflict-resolver',
    routes: [],
    render: () => (
      <ConflictResolver
        serverPayload={{ name: 'Warehouse A', capacity: 120 }}
        localDraft={{ name: 'Warehouse A1', capacity: 150 }}
        conflictVersion="v7"
        onRefetch={noop}
        onSaveMerged={noop}
        onDiscardConfirmed={noop}
      />
    ),
  },
]
