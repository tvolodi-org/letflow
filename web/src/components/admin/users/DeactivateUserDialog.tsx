import { useRef, useState } from 'react'
import { useModalFocus } from '@/components/ui/useModalFocus'
import { useGlossary } from '@/i18n/glossary'
import type { UsersMessages } from '@/pages/admin/usersMessages'
import type { CSSProperties } from 'react'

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
  const boxRef = useRef<HTMLDivElement | null>(null)
  useModalFocus(boxRef, { open, onClose: onCancel, busy: isSubmitting })
  if (!open) return null

  // The name of the user stays in bold: the message carries it in a {name} placeholder and the
  // dialog renders the two halves of the text around it.
  const [beforeName, afterName] = messages.deactivateText.split('{name}')

  return (
    <div ref={boxRef} tabIndex={-1} style={overlayStyle} role="dialog" aria-modal="true" aria-label={messages.deactivateTitle}>
      <div style={dialogStyle}>
        <h3 style={{ marginTop: 0 }}>{messages.deactivateTitle}</h3>
        <p>
          {beforeName}
          <strong>{displayName}</strong>
          {afterName}
        </p>

        <label style={{ display: 'block', marginBottom: 12 }}>
          <span style={{ display: 'block', marginBottom: 6, fontWeight: 600, fontSize: 14 }}>{words['admin.reasonOptional']}</span>
          <input value={reason} onChange={(event) => setReason(event.target.value)} style={{ width: '100%' }} />
        </label>

        <div style={{ display: 'flex', gap: 8, justifyContent: 'flex-end' }}>
          <button type="button" data-testid="deactivate-user-dialog-cancel" onClick={onCancel}>{words['action.cancel']}</button>
          <button
            type="button"
            data-testid="deactivate-user-dialog-confirm"
            onClick={() => onConfirm(reason.trim() || undefined)}
            disabled={isSubmitting}
          >
            {isSubmitting ? messages.deactivating : messages.deactivate}
          </button>
        </div>
      </div>
    </div>
  )
}

const overlayStyle: CSSProperties = {
  position: 'fixed',
  inset: 0,
  backgroundColor: 'var(--surface-overlay-slate)',
  display: 'flex',
  alignItems: 'center',
  justifyContent: 'center',
  zIndex: 30,
}

const dialogStyle: CSSProperties = {
  backgroundColor: 'var(--surface-card)',
  width: 'min(560px, calc(100vw - 2rem))',
  borderRadius: 8,
  padding: 20,
}
