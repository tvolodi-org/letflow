/** CountLinesPanel — REQ-822 (K7b). The lines of a count as cards, with loading, empty, load error and "load more". */
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { EmptyState } from '@/components/ui/EmptyState'
import { FormSection } from '@/components/ui/FormSection'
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
}: {
  orderId: string
  lines: ReturnType<typeof useCountLines>
  editable: boolean
  scannedLine?: number | null
  uncountedLine?: number | null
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
    <FormSection title={t('assets.sheet.lines.title')}>
      {editable && pickers.failed && (
        <Banner tone="danger" action={<Button variant="secondary" size="sm" onClick={pickers.retry}>{t('assets.count.retry')}</Button>}>
          {t('assets.sheet.pickers.error')}
        </Banner>
      )}
      {editable && anyPickerTruncated(...pickers.truncated) && <TruncatedNotice messageId="assets.pickers.truncated" count={MAX_ROWS} />}
      {query.isError ? (
        <RegisterError error={query.error} onRetry={() => void query.refetch()} />
      ) : query.isPending ? (
        <p className="lf-hint">{t('assets.count.loading')}</p>
      ) : rows.length === 0 ? (
        <EmptyState title={t('assets.sheet.lines.empty')} text={t('assets.sheet.lines.emptyText')} />
      ) : (
        <>
          <ul className="lf-countlines" data-testid="count-lines">
            {rows.map((line) => (
              <CountLineCard key={line.line_no} orderId={orderId} line={line} editable={editable} mark={mark(line.line_no)} pickers={pickers} name={name} />
            ))}
          </ul>
          <LoadMore visible={query.hasNextPage} loading={query.isFetchingNextPage} onClick={() => void query.fetchNextPage()} />
        </>
      )}
    </FormSection>
  )
}
