import type { TimelineEntry } from '@/types/api'
import { TimelineFeedItem } from './TimelineFeedItem'
import { useInstancePanelsText } from './instancePanelsMessages'

interface TimelineFeedProps {
  items: TimelineEntry[]
  isLoading: boolean
  hasMore: boolean
  onLoadMore: () => void
  isFetchingMore: boolean
}

export function TimelineFeed({
  items,
  isLoading,
  hasMore,
  onLoadMore,
  isFetchingMore,
}: TimelineFeedProps) {
  const t = useInstancePanelsText()

  if (isLoading && items.length === 0) {
    return <p>{t('instances.timeline.loading')}</p>
  }

  if (items.length === 0) {
    return <p style={{ color: 'var(--text-secondary)' }}>{t('instances.timeline.empty')}</p>
  }

  return (
    <>
      <div style={{ borderLeft: '2px solid var(--color-info-light)', paddingLeft: '1rem', display: 'grid', gap: '1rem' }}>
        {items.map((item) => (
          <TimelineFeedItem key={item.event_id} entry={item} />
        ))}
      </div>

      <div style={{ marginTop: '1rem', display: 'flex', alignItems: 'center', gap: '.75rem' }}>
        <span style={{ color: 'var(--text-secondary)', fontSize: '.8rem' }}>
          {t('instances.timeline.loaded', { count: items.length })}
        </span>
        {hasMore && (
          <button
            onClick={onLoadMore}
            disabled={isFetchingMore}
            style={{
              padding: '.35rem .8rem',
              border: '1px solid var(--color-neutral-400)',
              borderRadius: '4px',
              background: 'var(--surface-card)',
              cursor: 'pointer',
              fontSize: '.85rem',
            }}
          >
            {isFetchingMore ? t('instances.timeline.loadingMore') : t('instances.timeline.loadMore')}
          </button>
        )}
      </div>
    </>
  )
}
