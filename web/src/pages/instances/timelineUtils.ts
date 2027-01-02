import type { TimelineEntry } from '@/types/api'
import { formatDate } from '@/i18n/format'
import { getUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { catalogMessage, type CatalogText } from '@/i18n/catalogMessage'
import { instancePanelsMessages } from '@/components/instances/instancePanelsMessages'

/** The words of the timeline in one language. */
function textOf(locale: UiLocale): CatalogText {
  return catalogMessage(locale, instancePanelsMessages[locale])
}

/**
 * The server's own word for an actor that is not a user.
 *
 * `Letflow.Instances.resolve_actor_display_name/3` (lib/letflow/instances.ex) falls back to it when
 * the event carries no actor id, no token description and no actor label: the platform is the actor
 * of the event. A ru or a kk screen shows the word of the catalogue for it, never this literal
 * (T-5459).
 */
const SERVER_SYSTEM_ACTOR = 'system'

/**
 * True when the actor of the event is the platform itself: the server's literal, or no name at all.
 *
 * One rule for every place that shows the actor (the row of the timeline, the avatar, the cell of
 * the history table), so the word of the catalogue is reachable with real data.
 */
export function isSystemActor(actorDisplayName: string | null | undefined): boolean {
  const normalized = (actorDisplayName ?? '').trim()
  return normalized.length === 0 || normalized === SERVER_SYSTEM_ACTOR
}

export function getTimelineActorDisplayName(
  actorDisplayName: string | null | undefined,
  locale: UiLocale = getUiLocale(),
): string {
  const normalized = (actorDisplayName ?? '').trim()
  return isSystemActor(normalized) ? textOf(locale)('instances.timeline.actor.system') : normalized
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

/**
 * The fact the server's English sentence carries (T-5459).
 *
 * `Letflow.Instances.render_description/3` writes one English sentence per event; the timeline
 * shows the event in the language of the screen and the FACT the sentence carries beside it,
 * never the English sentence itself. The shapes below are the server's own; a sentence of another
 * shape yields nothing (the fact is then unknown), never a wrong value.
 */
const DETAIL_SHAPES: Record<string, { labelKey: string; shape: RegExp }> = {
  ATTACHMENT_ATTACHED: { labelKey: 'instances.timeline.detail.file', shape: /^(.*) attached by .*$/ },
  ATTACHMENT_REMOVED: { labelKey: 'instances.timeline.detail.file', shape: /^(.*) removed by .*$/ },
  EXECUTION_ERROR: {
    labelKey: 'instances.timeline.detail.error',
    shape: /^Execution error \((.*)\) reported by .*$/,
  },
  TIMER_FIRED: { labelKey: 'instances.timeline.detail.timer', shape: /^Timer (.*) fired$/ },
  SUB_PROCESS_COMPLETED: {
    labelKey: 'instances.timeline.detail.process',
    shape: /^Sub-process (.*) completed by .*$/,
  },
}

/** The server's placeholder for an error type the event does not carry. */
const UNKNOWN_ERROR_TYPE = 'unknown'

/** The fact of an event, with the word that names it: null when the event carries none. */
export function getTimelineDetail(
  entry: TimelineEntry,
  locale: UiLocale = getUiLocale(),
): { labelKey: string; value: string } | null {
  const shape = DETAIL_SHAPES[entry.event_type]
  if (!shape) return null
  const match = shape.shape.exec(entry.description ?? '')
  const value = match?.[1]?.trim()
  if (!value) return null
  return {
    labelKey: shape.labelKey,
    value:
      value === UNKNOWN_ERROR_TYPE ? textOf(locale)('instances.timeline.detail.unknown') : value,
  }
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
