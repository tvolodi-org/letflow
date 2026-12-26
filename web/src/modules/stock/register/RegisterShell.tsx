/** RegisterShell — GH 3767 / REQ-724. Error banner and Load more button shared by the two register screens. */
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { isServerBusy } from '@/api/busyRetry'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { FetchError } from '@/components/ui/FetchError'
import { errorKind } from './stockRegisterModel'

/** `back` (record panes only): a not-found record gets a link to its list; a missing record is never worded as no access (platform NOTES rule 26). */
export function RegisterError({ error, onRetry, back }: { error: unknown; onRetry: () => void; back?: { to: string; label: string } }) {
  const intl = useIntl()
  if (isServerBusy(error)) return <FetchError busy onRetry={onRetry} />
  const kind = errorKind(error)
  const retry =
    kind === 'notFound' && back ? (
      <Link to={back.to} className="lf-btn lf-btn--ghost lf-btn--sm lf-not-found-back" data-testid="register-not-found-back">{back.label}</Link>
    ) : kind === 'notFound' || kind === 'forbidden' ? undefined : (
      <Button variant="secondary" size="sm" onClick={onRetry}>
        {intl.formatMessage({ id: 'stock.common.retry' })}
      </Button>
    )
  return (
    <Banner tone={kind === 'notFound' ? 'info' : 'danger'} action={retry}>
      {intl.formatMessage({ id: `stock.error.${kind}` })}
    </Banner>
  )
}

export function LoadMore({ visible, loading, onClick }: { visible: boolean; loading: boolean; onClick: () => void }) {
  const intl = useIntl()
  if (!visible) return null
  return (
    <div className="lf-btn-row">
      <Button variant="secondary" loading={loading} onClick={onClick} data-testid="load-more">
        {intl.formatMessage({ id: 'stock.common.loadMore' })}
      </Button>
    </div>
  )
}
