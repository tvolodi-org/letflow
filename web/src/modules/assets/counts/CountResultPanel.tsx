/** CountResultPanel — REQ-822 (K7c). The result of a count: one row per difference with the decision of the line, and
 *  the signature. The panel is the whole result of the count: nothing is decided and nothing is signed before the
 *  sheet is signed, and the result is read only after it is signed.
 *
 *  The panel holds the lines whose decision is changed and not saved: the signing stops at them, the line is
 *  marked and the page scrolls to it. Nothing is sent while a decision waits to be saved.
 *
 *  Only the person who may sign decides: a reader outside the signing role reads the decisions of the lines. */
import { useCallback, useState } from 'react'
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
  const [dirty, setDirty] = useState<Record<number, boolean>>({})
  const [blocked, setBlocked] = useState<number[]>([])
  const query = useQuery({
    queryKey: assetsQueryKeys.countResult(tenantId, order.id),
    queryFn: () => assetCountsApi.result(order.id),
    retry: false,
  })
  // The same reference when nothing changed: the rows report their state on every render.
  const markDirty = useCallback((lineNo: number, isDirty: boolean) => {
    setDirty((prev) => {
      if (!!prev[lineNo] === isDirty) return prev
      const next = { ...prev }
      if (isDirty) next[lineNo] = true
      else delete next[lineNo]
      return next
    })
  }, [])
  // The signing stops at a line whose decision is not saved: the line is marked and the page scrolls to it.
  const block = useCallback((lines: number[]) => {
    setBlocked(lines)
    const first = lines[0]
    if (first === undefined) return
    const el = document.querySelector(`[data-testid="result-line-${first}"]`) as unknown as
      | { scrollIntoView?: (arg?: { block?: string }) => void }
      | null
    el?.scrollIntoView?.({ block: 'center' })
  }, [])
  const state = query.isPending ? 'loading' : query.isError ? classifyError(query.error) : 'success'
  return (
    <QueryStateBoundary state={state} onRetry={() => void query.refetch()}>
      {query.data && (
        <ResultBody
          order={order}
          result={query.data}
          refused={refused}
          onRefused={setRefused}
          dirty={dirty}
          blocked={blocked}
          onDirty={markDirty}
          onBlocked={block}
        />
      )}
    </QueryStateBoundary>
  )
}

function ResultBody({
  order,
  result,
  refused,
  onRefused,
  dirty,
  blocked,
  onDirty,
  onBlocked,
}: {
  order: AssetCountOrder
  result: CountResult
  refused: number | null
  onRefused: (lineNo: number | null) => void
  dirty: Record<number, boolean>
  blocked: number[]
  onDirty: (lineNo: number, dirty: boolean) => void
  onBlocked: (lines: number[]) => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  // The decisions are open to the person who may sign: the server refuses the decision of anybody else
  // (`CountSigner.check` -> `signer_role_not_held`), so a reader outside the signing role reads them.
  const editable = result.status === 'sheet_signed' && result.signer_role.configured && result.signer_role.held
  const signed = result.status === 'signed' || result.signed_at !== null
  const unsaved = Object.keys(dirty).filter((k) => dirty[Number(k)]).map((k) => Number(k))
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
              blocked={blocked.includes(line.line_no) && !!dirty[line.line_no]}
              signed={signed}
              onDirty={onDirty}
              onRefused={() => onRefused(line.line_no)}
            />
          ))}
        </ul>
      )}
      <CountResultSign
        orderId={order.id}
        result={result}
        unsaved={unsaved}
        onBlocked={onBlocked}
        onRefused={onRefused}
      />
    </FormSection>
  )
}
