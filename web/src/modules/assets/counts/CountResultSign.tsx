/** CountResultSign — REQ-822 (K7c). The sign action of the count result, and the texts that stand in its place: the
 *  signing role is not set up in this company, or this person does not hold it, or the approval route names one person.
 *  The question before signing says how many draft documents it makes and that the register changes only when they
 *  are posted. A refusal names the line and keeps every decision. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { useToast } from '@/hooks/useToast'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { formatEventTime } from '../documents/documentsModel'
import { assetCountsApi, type CountResult } from './assetCounts.api'
import { draftCount, refusedLineOf, resultErrorId, signerText } from './countResultModel'
import { useAssetCountsWrite } from './useAssetCountsWrite'

export function CountResultSign({
  orderId,
  result,
  onRefused,
}: {
  orderId: string
  result: CountResult
  /** Called with the line the server refused, or with null when it named no line. */
  onRefused: (lineNo: number | null) => void
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const toast = useToast()
  const locale = useUiLocale()
  const { userId } = useAccess()
  const session = useAuth().session
  const [asking, setAsking] = useState(false)
  const write = useAssetCountsWrite(() => assetCountsApi.sign(orderId))
  const signer = result.signer_role
  const text = signerText(signer)
  const drafts = draftCount(result.lines)
  const refusedLine = write.error !== null ? refusedLineOf(write.error) : null
  const signed = result.status === 'signed' || result.signed_at !== null

  async function confirm() {
    const res = await write.submit(undefined)
    setAsking(false)
    if (res.ok) toast.success(t('assets.result.sign.toast'))
    else onRefused(refusedLineOf(res.error))
  }

  if (signed) {
    const who =
      result.signed_by !== null && result.signed_by === userId && session?.display_name
        ? t('assets.result.signed.who', { who: session.display_name })
        : signer.name !== ''
          ? t('assets.result.signed.role', { role: signer.name })
          : t('assets.result.signed.person')
    return (
      <div className="lf-form" data-testid="result-signed">
        {result.signed_at && (
          <p data-testid="result-signed-at">
            {t('assets.result.signed.when', { time: formatEventTime(result.signed_at, locale, t('assets.common.dash')) })}
          </p>
        )}
        <p data-testid="result-signed-by">{who}</p>
        {result.result_number && <p className="lf-hint mono">{result.result_number}</p>}
      </div>
    )
  }

  return (
    <div className="lf-form" data-testid="result-sign">
      {write.error !== null && (
        <div data-testid="result-sign-error">
          <Banner tone="danger">
            {refusedLine !== null
              ? t('assets.result.sign.refused', { line: refusedLine, reason: t(resultErrorId(write.error)) })
              : t(resultErrorId(write.error))}
          </Banner>
        </div>
      )}
      <div className="lf-form__actions">
        {text === null ? (
          <Button
            variant="primary"
            size="md"
            loading={write.isPending}
            onClick={() => {
              write.reset()
              setAsking(true)
            }}
            data-testid="result-sign-button"
          >
            {t('assets.result.sign.button')}
          </Button>
        ) : (
          <p className="lf-hint" data-testid="result-sign-text">{t(text.id, text.values)}</p>
        )}
      </div>
      {asking && (
        <ConfirmDialog
          open
          title={t('assets.result.sign.confirm.title')}
          body={drafts > 0 ? t('assets.result.sign.confirm.body', { count: drafts }) : t('assets.result.sign.confirm.bodyNone')}
          confirmText={t('assets.result.sign.button')}
          cancelText={t('assets.count.confirm.keep')}
          isLoading={write.isPending}
          onConfirm={() => void confirm()}
          onCancel={() => setAsking(false)}
        />
      )}
    </div>
  )
}
