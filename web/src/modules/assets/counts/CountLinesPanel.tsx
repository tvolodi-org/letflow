/** CountLinesPanel — REQ-822 (K7b). The lines of a count as cards, with loading, empty, load error and "load more". */
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { EmptyState } from '@/components/ui/EmptyState'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { anyPickerTruncated } from '../assetsPickers'
import { useNames } from '../assetsNames'
import { LoadMore, RegisterError } from '../register/RegisterShell'
import { CountLineCard, type LineMark } from './CountLineCard'
import { useCountPickers, type useCountLines } from './useCountSheet'

export function CountLinesPanel({
  orderId,
  lines,
  editable,
  scannedLine = null,
  uncountedLine = null,
  progress = false,
  onAnswered,
}: {
  orderId: string
  lines: ReturnType<typeof useCountLines>
  editable: boolean
  scannedLine?: number | null
  uncountedLine?: number | null
  /** Show "Counted n of m" (from the loaded lines) beside the heading. */
  progress?: boolean
  /** Called when a Found or Not found save of a line is answered. */
  onAnswered?: () => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { query, rows } = lines
  const pickers = useCountPickers(editable)
  const name = useNames(
    (query.data?.pages ?? []).map((p) => ({
      location_node: p.rows.flatMap((r) => [r.book_location_id, r.observed_location_id]).filter((v): v is string => !!v),
      org_employee: p.rows
        .flatMap((r) => [
          r.book_material_responsible_id,
          r.book_actual_user_id,
          r.observed_material_responsible_id,
          r.observed_actual_user_id,
        ])
        .filter((v): v is string => !!v),
    })),
  )
  const mark = (no: number): LineMark => (no === uncountedLine ? 'uncounted' : no === scannedLine ? 'scanned' : null)
  return (
    <section className="lf-form__section">
      <div className="lf-counthead">
        <h3 className="lf-form__title">{t('assets.sheet.lines.title')}</h3>
        {progress && rows.length > 0 && (
          <span data-testid="count-progress">
            {intl.formatMessage(
              { id: query.hasNextPage ? 'assets.sheet.lines.progressLoaded' : 'assets.sheet.lines.progress' },
              { done: rows.filter((l) => l.counted_quantity !== null).length, total: rows.length },
            )}
          </span>
        )}
      </div>
      {editable && pickers.failed && (
        <Banner tone="danger" action={<Button variant="secondary" size="sm" onClick={pickers.retry}>{t('assets.count.retry')}</Button>}>
          {t('assets.sheet.pickers.error')}
        </Banner>
      )}
      {editable && anyPickerTruncated(...pickers.truncated) && <TruncatedNotice messageId="assets.pickers.truncated" count={MAX_ROWS} />}
      {query.isPending && rows.length === 0 ? (
        <p className="lf-hint">{t('assets.count.loading')}</p>
      ) : rows.length === 0 ? (
        query.isError ? (
          <RegisterError error={query.error} onRetry={() => void query.refetch()} />
        ) : (
          <EmptyState title={t('assets.sheet.lines.empty')} text={t('assets.sheet.lines.emptyText')} />
        )
      ) : (
        <>
          {/* A later page that fails keeps the lines that are there: a value the person typed does not go with them. */}
          {query.isError && <RegisterError error={query.error} onRetry={() => void query.refetch()} />}
          <ul className="lf-countlines" data-testid="count-lines">
            {rows.map((line) => (
              <CountLineCard key={line.line_no} orderId={orderId} line={line} editable={editable} mark={mark(line.line_no)} pickers={pickers} name={name} onAnswered={onAnswered} />
            ))}
          </ul>
          <LoadMore visible={query.hasNextPage} loading={query.isFetchingNextPage} onClick={() => void query.fetchNextPage()} />
        </>
      )}
    </section>
  )
}
