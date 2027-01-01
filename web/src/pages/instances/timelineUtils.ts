import type { TimelineEntry } from '@/types/api'
import { formatDate } from '@/i18n/format'
import { getUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { catalogMessage, type CatalogText } from '@/i18n/catalogMessage'
import { instancePanelsMessages } from '@/components/instances/instancePanelsMessages'

/** The words of the timeline in one language. */
function textOf(locale: UiLocale): CatalogText {
  return catalogMessage(locale, instancePanelsMessages[locale])
}

export function getTimelineActorDisplayName(
  actorDisplayName: string | null | undefined,
  locale: UiLocale = getUiLocale(),
): string {
  const normalized = (actorDisplayName ?? '').trim()
  return normalized.length > 0 ? normalized : textOf(locale)('instances.timeline.actor.system')
}

export function getTimelineSecondaryContext(entry: TimelineEntry, locale: UiLocale = getUiLocale()): string {
  const t = textOf(locale)
  const parts: string[] = []

  if (entry.node_id) {
    parts.push(t('instances.timeline.node', { id: entry.node_id }))
  }

  if (entry.task_id) {
    parts.push(t('instances.timeline.task', { id: entry.task_id }))
  }

  return parts.join(' • ')
}

export function mergeTimelineItems(
  currentItems: TimelineEntry[],
  incomingItems: TimelineEntry[],
  cursor: string | undefined,
): TimelineEntry[] {
  return cursor ? [...currentItems, ...incomingItems] : incomingItems
}

export function getTimelineDotColour(eventType: string): string {
  if (eventType.startsWith('INSTANCE_')) return 'var(--color-info)'
  if (eventType.startsWith('TASK_') || eventType.startsWith('HUMAN_TASK_')) return 'var(--color-success)'
  if (eventType.startsWith('ERROR_')) return 'var(--color-error)'
  if (eventType.startsWith('TIMER_')) return 'var(--color-warning)'
  return 'var(--text-secondary)'
}

export function getRelativeTime(isoTimestamp: string, locale: UiLocale = getUiLocale()): string {
  const t = textOf(locale)
  const ts = new Date(isoTimestamp)
  if (Number.isNaN(ts.getTime())) return t('instances.timeline.relative.unknown')

  const diffMs = Date.now() - ts.getTime()
  const diffSeconds = Math.floor(diffMs / 1000)
  if (diffSeconds < 60) return t('instances.timeline.relative.now')

  const diffMinutes = Math.floor(diffSeconds / 60)
  if (diffMinutes < 60) return t('instances.timeline.relative.minutes', { count: diffMinutes })

  const diffHours = Math.floor(diffMinutes / 60)
  if (diffHours < 24) return t('instances.timeline.relative.hours', { count: diffHours })

  const diffDays = Math.floor(diffHours / 24)
  if (diffDays < 7) return t('instances.timeline.relative.days', { count: diffDays })

  return formatDate(ts)
}
