import { useMemo, useState } from 'react'
import { useInstanceEvents, useInstanceTimeline, type EventFilters } from '@/hooks/useInstances'
import { EventJsonExpandable } from './EventJsonExpandable'
import { RebindEventDetails } from './RebindEventDetails'
import { formatDateTime } from '@/i18n/format'
import { DateTimeField } from '@/components/ui/DateField'
import { Select } from '@/components/ui/Select'
import { Button } from '@/components/ui/Button'
import { FilterBar } from '@/components/ui/FilterBar'
import { useGlossary } from '@/i18n/glossary'
import { getTimelineActorDisplayName } from '@/pages/instances/timelineUtils'
import { useInstancePanelsText, useInstanceEventWord } from './instancePanelsMessages'

interface EventHistoryPanelProps {
  instanceId: string
}

function toIsoOrUndefined(value: string): string | undefined {
  if (!value) return undefined
  const date = new Date(value)
  if (Number.isNaN(date.getTime())) return undefined
  return date.toISOString()
}

function compactFilters(filters: EventFilters): EventFilters {
  const compacted: EventFilters = {}
  if (filters.event_type) compacted.event_type = filters.event_type
  if (filters.from) compacted.from = filters.from
  if (filters.to) compacted.to = filters.to
  return compacted
}

export function EventHistoryPanel({ instanceId }: EventHistoryPanelProps) {
  const t = useInstancePanelsText()
  const g = useGlossary()
  const eventWord = useInstanceEventWord()
  const [draftEventType, setDraftEventType] = useState('')
  const [draftFrom, setDraftFrom] = useState('')
  const [draftTo, setDraftTo] = useState('')
  const [appliedFilters, setAppliedFilters] = useState<EventFilters>({})

  const eventsQuery = useInstanceEvents(instanceId, appliedFilters)

  // REQ-432 design §4 — the History tab's own EventRecord projection never
  // carries a resolved actor display name (only a raw actor_id). The
  // Timeline tab's projection does resolve one (`actor_display_name`), via
  // the only backend code path that does an id->name lookup unrestricted to
  // any authenticated, tenant-scoped caller. Cross-referenced here by
  // event_id (both projections carry it) rather than duplicating that
  // resolution logic or calling the :UsersManage-gated identity route.
  const timelineQuery = useInstanceTimeline(instanceId, { page_size: 100 })

  const actorNameByEventId = useMemo(() => {
    const map = new Map<string, string>()
    for (const item of timelineQuery.data?.items ?? []) {
      if (item.event_id && item.actor_display_name) {
        map.set(item.event_id, item.actor_display_name)
      }
    }
    return map
  }, [timelineQuery.data])

  const events = useMemo(() => {
    const raw = eventsQuery.data as unknown
    if (Array.isArray(raw)) return raw
    if (raw && typeof raw === 'object') {
      const items = (raw as { items?: unknown }).items
      if (Array.isArray(items)) return items
    }
    return []
  }, [eventsQuery.data])

  const eventTypeOptions = useMemo(() => {
    const values = new Set<string>()
    for (const event of events) {
      if (event.event_type) values.add(event.event_type)
    }
    return Array.from(values).sort()
  }, [events])

  const onApply = () => {
    const filters = compactFilters({
      event_type: draftEventType || undefined,
      from: toIsoOrUndefined(draftFrom),
      to: toIsoOrUndefined(draftTo),
    })
    setAppliedFilters(filters)
  }

  const onClear = () => {
    setDraftEventType('')
    setDraftFrom('')
    setDraftTo('')
    setAppliedFilters({})
  }

  /** The number of the filters that are applied: the shared bar shows its clear action when it is not zero. */
  const activeFilterCount =
    (appliedFilters.event_type ? 1 : 0) + (appliedFilters.from ? 1 : 0) + (appliedFilters.to ? 1 : 0)

  return (
    // T-5459, point 6: the section is an item of the grid of the content column (`.lf-content`).
    // Without `min-width: 0` it takes the width of its widest child — the table of 640 px — and the
    // page itself scrolls sideways on a phone (the measure of 1 Jan 2027: the document of the
    // harness screen was 656 px in a window of 390 px). With it the frame of the table keeps the
    // width of the panel and the table scrolls inside the frame.
    <section style={{ minWidth: 0 }}>
      <FilterBar activeCount={activeFilterCount} onClear={onClear} testId="event-history-filter-bar">
        <div style={{ display: 'flex', gap: '.6rem', flexWrap: 'wrap', alignItems: 'end' }}>
          <Select
            label={g['admin.eventType']}
            value={draftEventType}
            onChange={setDraftEventType}
            placeholder={t('instances.history.filter.all')}
            options={eventTypeOptions.map((eventType) => ({
              value: eventType,
              // The filter names the event in the language of the screen, as the rows below do; the
              // code of the event stays the value of the option (the query sends the code).
              label: eventWord(eventType) ?? eventType,
            }))}
            width="m"
          />

          {/* The dates of the range are typed in the shared date-time field (platform design rule 10):
              the browser's own input shows mm/dd/yyyy on a ru screen (GUI audit F23). The field takes
              and gives `YYYY-MM-DDTHH:mm`, so the query carries the same range as before. */}
          <DateTimeField label={t('instances.history.filter.from')} value={draftFrom} onChange={setDraftFrom} />

          <DateTimeField label={t('instances.history.filter.to')} value={draftTo} onChange={setDraftTo} />

          <Button variant="primary" size="sm" onClick={onApply} data-testid="event-history-apply">
            {t('instances.history.filter.apply')}
          </Button>
        </div>
      </FilterBar>

      {eventsQuery.isLoading && <p>{t('instances.history.loading')}</p>}
      {eventsQuery.error && (
        <p role="alert" style={{ color: 'var(--color-error-dark)' }}>
          {t('instances.history.failed')}
        </p>
      )}

      {!eventsQuery.isLoading && !eventsQuery.error && (
        <>
          {events.length > 0 ? (
            <>
              <div style={{ color: 'var(--text-secondary)', fontSize: '.8rem', marginBottom: '.45rem' }}>
                {t('instances.history.showing', { count: events.length })}
              </div>
              {/* The table scrolls inside its own frame: on a phone the page itself never scrolls
                  sideways (the design of 1 Jan 2027). The table keeps a width of its own, so its
                  columns are not squeezed into one letter. */}
              <div style={{ overflowX: 'auto', maxWidth: '100%' }}>
                <table style={{ width: '100%', minWidth: '640px', borderCollapse: 'collapse', fontSize: '.85rem' }}>
                  <thead>
                    <tr style={{ background: 'var(--color-neutral-100)', textAlign: 'left' }}>
                      <th style={{ padding: '.5rem .75rem' }}>#</th>
                      <th style={{ padding: '.5rem .75rem' }}>{t('instances.history.col.type')}</th>
                      <th style={{ padding: '.5rem .75rem' }}>{t('instances.history.col.actor')}</th>
                      <th style={{ padding: '.5rem .75rem' }}>{t('instances.history.col.time')}</th>
                      <th style={{ padding: '.5rem .75rem' }}>{t('instances.history.col.payload')}</th>
                    </tr>
                  </thead>
                  <tbody>
                    {events.map((event) => {
                      // The name of the actor comes from the timeline, in the language of the screen:
                      // the server's own word for the platform ("system") is the catalogue's word
                      // here too (T-5459), so the cell of the history reads "система" / "жүйе".
                      const rawActorName = actorNameByEventId.get(event.event_id) ?? null
                      const resolvedActorName = rawActorName
                        ? getTimelineActorDisplayName(rawActorName)
                        : null
                      const actorFallback = typeof event.actor_id === 'string' && event.actor_id
                        ? event.actor_id.slice(0, 8)
                        : t('instances.history.actor.system')
                      const isRebindEvent = event.event_type === 'INSTANCE_PINS_REBOUND'
                      // The event stands in words; its code stands beside it in small mono, for the support.
                      // An event the catalogue has no word for shows its code alone.
                      const word = eventWord(event.event_type)

                      return (
                        <tr key={event.event_id} style={{ borderBottom: '1px solid var(--border-default)', verticalAlign: 'top' }}>
                          <td style={{ padding: '.5rem .75rem', color: 'var(--color-neutral-500)', fontFamily: 'monospace' }}>
                            {event.sequence_number}
                          </td>
                          <td style={{ padding: '.5rem .75rem' }}>
                            {word ? (
                              <span>
                                <span>{word}</span>{' '}
                                <code style={{ fontFamily: 'monospace', fontSize: '.75rem', color: 'var(--text-secondary)' }}>
                                  {event.event_type}
                                </code>
                              </span>
                            ) : (
                              <code style={{ fontFamily: 'monospace', fontSize: '.8rem' }}>{event.event_type}</code>
                            )}
                          </td>
                          <td style={{ padding: '.5rem .75rem', color: 'var(--text-secondary)', fontFamily: 'monospace', fontSize: '.8rem' }}>
                            {resolvedActorName ?? actorFallback}
                          </td>
                          <td style={{ padding: '.5rem .75rem', color: 'var(--text-secondary)' }}>
                            {formatDateTime(event.created_at)}
                          </td>
                          <td style={{ padding: '.5rem .75rem', minWidth: '180px' }}>
                            {isRebindEvent ? (
                              <RebindEventDetails
                                payload={event.payload ?? {}}
                                resolvedActorName={resolvedActorName}
                              />
                            ) : (
                              <EventJsonExpandable payload={event.payload ?? {}} />
                            )}
                          </td>
                        </tr>
                      )
                    })}
                  </tbody>
                </table>
              </div>
            </>
          ) : (
            <p style={{ color: 'var(--text-secondary)', margin: 0 }}>{t('instances.history.empty')}</p>
          )}
        </>
      )}

      {(appliedFilters.from || appliedFilters.to) && (
        <div style={{ marginTop: '.6rem', color: 'var(--text-secondary)', fontSize: '.78rem' }}>
          {t('instances.history.range', {
            from: appliedFilters.from ? formatDateTime(appliedFilters.from) : '',
            to: appliedFilters.to ? formatDateTime(appliedFilters.to) : '',
          })}
        </div>
      )}
    </section>
  )
}
