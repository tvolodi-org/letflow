/** CountResultPanel — REQ-822 (K7c). The result of a count: one row per difference with the decision of the line, and
 *  the signature. The panel is the whole result of the count: nothing is decided and nothing is signed before the
 *  sheet is signed, and the result is read only after it is signed. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { useQuery } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { Banner } from '@/components/ui/Banner'
import { EmptyState } from '@/components/ui/EmptyState'
import { FormSection } from '@/components/ui/FormSection'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { classifyError } from '@/utils/classifyError'
import { assetsQueryKeys } from '../assetsQueryKeys'
import { assetCountsApi, type AssetCountOrder, type CountResult } from './assetCounts.api'
import { CountResultRow } from './CountResultRow'
import { CountResultSign } from './CountResultSign'

export function CountResultPanel({ order }: { order: AssetCountOrder }) {
  const tenantId = useAuth().session?.tenant_id ?? ''
  const [refused, setRefused] = useState<number | null>(null)
  const query = useQuery({
    queryKey: assetsQueryKeys.countResult(tenantId, order.id),
    queryFn: () => assetCountsApi.result(order.id),
    retry: false,
  })
  const state = query.isPending ? 'loading' : query.isError ? classifyError(query.error) : 'success'
  return (
    <QueryStateBoundary state={state} onRetry={() => void query.refetch()}>
      {query.data && <ResultBody order={order} result={query.data} refused={refused} onRefused={setRefused} />}
    </QueryStateBoundary>
  )
}

function ResultBody({
  order,
  result,
  refused,
  onRefused,
}: {
  order: AssetCountOrder
  result: CountResult
  refused: number | null
  onRefused: (lineNo: number | null) => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const editable = result.status === 'sheet_signed'
  return (
    <FormSection title={t('assets.result.title')} data-testid="count-result">
      {result.too_large && <Banner tone="danger">{t('assets.result.reason.result_too_large')}</Banner>}
      {result.lines.length === 0 ? (
        <EmptyState title={t('assets.result.empty')} text={t('assets.result.emptyText')} />
      ) : (
        <ul className="lf-countlines" data-testid="result-lines">
          {result.lines.map((line) => (
            <CountResultRow
              key={line.line_no}
              orderId={order.id}
              line={line}
              editable={editable && !result.too_large}
              refused={refused === line.line_no}
              onRefused={() => onRefused(line.line_no)}
            />
          ))}
        </ul>
      )}
      <CountResultSign orderId={order.id} result={result} onRefused={onRefused} />
    </FormSection>
  )
}
