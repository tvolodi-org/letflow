/** CountResultSign — REQ-822 (K7c). The sign action of the count result, and the texts that stand in its place: the
 *  signing role is not set up in this company, or this person does not hold it, or the approval route names one person.
 *  The question before signing says how many draft documents it makes and that the register changes only when they
 *  are posted. A refusal names the line and keeps every decision.
 *
 *  A decision that is not saved is never lost: the signing does not open the question, the line is marked and the
 *  page scrolls to it; nothing is sent. The sentence about who signs stands where the button would be, as normal
 *  text, and names the role as the list of roles names it. */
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
import { draftCount, refusedLineOf, resultErrorId, signerRoleName, signerText } from './countResultModel'
import { useAssetCountsWrite } from './useAssetCountsWrite'

export function CountResultSign({
  orderId,
  result,
  unsaved,
  onBlocked,
  onRefused,
}: {
  orderId: string
  result: CountResult
  /** The lines whose decision is changed and not saved. */
  unsaved: number[]
  /** Called with those lines: the signing stops and the page scrolls to the first. */
  onBlocked: (lines: number[]) => void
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
  const role = signerRoleName(signer.name, locale, t)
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
    // One sentence says who signed and when: the name of the person when the server gives it, the role, the time.
    const who =
      result.signed_by !== null && result.signed_by === userId && session?.display_name ? session.display_name : ''
    const parts = [
      who,
      signer.name === '' ? t('assets.result.signed.person') : role,
      result.signed_at ? formatEventTime(result.signed_at, locale, t('assets.common.dash')) : '',
    ]
      .filter(Boolean)
      .join(', ')
    return (
      <div className="lf-form" data-testid="result-signed">
        <p data-testid="result-signed-by">{t('assets.result.signed.summary', { who: parts })}</p>
        {result.result_number && (
          <p className="lf-hint mono" data-testid="result-number">
            {t('assets.result.resultNumber', { number: result.result_number })}
          </p>
        )}
      </div>
    )
  }

  return (
    <div className="lf-form" data-testid="result-sign">
      {write.error !== null && (
        <div data-testid="result-sign-error">
          <Banner tone="danger">
            {refusedLine !== null
              ? t('assets.result.sign.refused', { line: refusedLine, reason: t(resultErrorId(write.error, 'assets.result.reason.signFailed')) })
              : t(resultErrorId(write.error, 'assets.result.reason.signFailed'))}
          </Banner>
        </div>
      )}
      {text === null ? (
        <div className="lf-form__actions">
          <Button
            variant="primary"
            size="md"
            loading={write.isPending}
            onClick={() => {
              write.reset()
              // A decision that is not saved stops the signing: the line is marked and nothing is sent.
              if (unsaved.length > 0) {
                onBlocked(unsaved)
                return
              }
              setAsking(true)
            }}
            data-testid="result-sign-button"
          >
            {t('assets.result.sign.button')}
          </Button>
        </div>
      ) : (
        // The sentence stands where the button would be: on the left, as normal text.
        <p data-testid="result-sign-text">
          {t(text.id, text.id === 'assets.result.sign.personNamed' ? undefined : { name: role })}
        </p>
      )}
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
