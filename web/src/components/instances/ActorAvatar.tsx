import { isSystemActor } from '@/pages/instances/timelineUtils'
import { useInstancePanelsText } from './instancePanelsMessages'

interface ActorAvatarProps {
  displayName: string | null | undefined
  size?: number
}

const AVATAR_PALETTE = [
  'var(--color-avatar-blue)',
  'var(--color-avatar-teal)',
  'var(--color-avatar-violet)',
  'var(--color-avatar-orange)',
  'var(--color-avatar-cyan)',
  'var(--color-avatar-green)',
  'var(--color-avatar-purple)',
  'var(--color-avatar-sky)',
  'var(--color-avatar-rust)',
  'var(--color-avatar-indigo)',
]

function hashText(value: string): number {
  let hash = 0
  for (let i = 0; i < value.length; i += 1) {
    hash = (hash << 5) - hash + value.charCodeAt(i)
    hash |= 0
  }
  return Math.abs(hash)
}

function buildInitials(displayName: string): string {
  const parts = displayName
    .trim()
    .split(/\s+/)
    .filter(Boolean)

  if (parts.length === 0) return 'SY'
  if (parts.length === 1) return parts[0].slice(0, 1).toUpperCase()

  const first = parts[0].slice(0, 1).toUpperCase()
  const last = parts[parts.length - 1].slice(0, 1).toUpperCase()
  return `${first}${last}`
}

export function ActorAvatar({ displayName, size = 36 }: ActorAvatarProps) {
  const t = useInstancePanelsText()
  const normalized = (displayName ?? '').trim()
  // The server's literal "system" is the platform itself, so the avatar of the platform wears the
  // word of the catalogue (T-5459) — a ru or a kk screen said "System actor" before.
  const isSystem = isSystemActor(normalized)
  const paletteIndex = isSystem ? 0 : hashText(normalized) % AVATAR_PALETTE.length
  const backgroundColor = isSystem ? 'var(--text-secondary)' : AVATAR_PALETTE[paletteIndex]
  const initials = isSystem ? 'SY' : buildInitials(normalized)
  // The name of the screen reader and the tooltip of the mouse: both in the language of the screen.
  const label = isSystem
    ? t('instances.timeline.actor.system')
    : t('instances.timeline.actor.person', { name: normalized })
  const title = isSystem ? t('instances.timeline.actor.system') : normalized

  return (
    <div
      data-testid="actor-avatar"
      aria-label={label}
      title={title}
      style={{
        width: `${size}px`,
        height: `${size}px`,
        borderRadius: '9999px',
        background: backgroundColor,
        color: 'var(--text-inverse)',
        display: 'inline-flex',
        alignItems: 'center',
        justifyContent: 'center',
        fontWeight: 700,
        fontSize: `${Math.round(size * 0.4)}px`,
        lineHeight: 1,
        userSelect: 'none',
      }}
    >
      {initials}
    </div>
  )
}
