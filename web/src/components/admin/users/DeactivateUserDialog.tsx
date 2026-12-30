import { useState } from 'react'
import { Dialog } from '@/components/ui/Dialog'
import { Field } from '@/components/ui/Field'
import { useGlossary } from '@/i18n/glossary'
import type { UsersMessages } from '@/pages/admin/usersMessages'

type Props = {
  open: boolean
  displayName: string
  isSubmitting: boolean
  messages: UsersMessages
  onCancel: () => void
  onConfirm: (reason?: string) => void
}

export function DeactivateUserDialog({ open, displayName, isSubmitting, messages, onCancel, onConfirm }: Props) {
  const [reason, setReason] = useState('')
  const words = useGlossary()

  // The name of the user stays in bold: the message carries it in a {name} placeholder and the
  // dialog renders the two halves of the text around it.
  const [beforeName, afterName] = messages.deactivateText.split('{name}')

  return (
    <Dialog
      open={open}
      testId="deactivate-user-dialog"
      title={messages.deactivateTitle}
      confirmText={isSubmitting ? messages.deactivating : messages.deactivate}
      cancelText={words['action.cancel']}
      confirmVariant="danger"
      isLoading={isSubmitting}
      onCancel={onCancel}
      onConfirm={() => onConfirm(reason.trim() || undefined)}
    >
      <p>
        {beforeName}
        <strong>{displayName}</strong>
        {afterName}
      </p>
      <Field label={words['admin.reasonOptional']}>
        <input
          value={reason}
          onChange={(event) => setReason(event.target.value)}
          // Enter in the reason must not deactivate the user.
          onKeyDown={(event) => {
            if (event.key === 'Enter') event.preventDefault()
          }}
        />
      </Field>
    </Dialog>
  )
}
