/** CountStateAction — REQ-822 (K7b). The one main action of a state (open the count, close the count): asks once, says
 *  what follows, and shows the server's refusal in words at the action. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { useToast } from '@/hooks/useToast'
import { sheetErrorId } from './countSheetModel'
import { useAssetCountsWrite } from './useAssetCountsWrite'

export function CountStateAction(props: {
  kind: 'open' | 'close'
  call: () => Promise<unknown>
  extraBody?: string
  onRefused?: (error: unknown) => void
}) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const toast = useToast()
  const [asking, setAsking] = useState(false)
  const run = useAssetCountsWrite(async () => {
    try {
      return await props.call()
    } catch (err) {
      props.onRefused?.(err)
      throw err
    }
  })

  async function confirm() {
    const res = await run.submit(undefined)
    setAsking(false)
    if (res.ok) toast.success(t(props.kind === 'open' ? 'assets.sheet.toast.opened' : 'assets.sheet.toast.closed'))
  }

  const body = [t(`assets.sheet.confirm.${props.kind}.body`), props.extraBody].filter(Boolean).join(' ')
  return (
    <div className="lf-form" data-testid={`count-${props.kind}-action`}>
      {run.error !== null && <Banner tone="danger">{t(sheetErrorId(run.error))}</Banner>}
      <div className="lf-form__actions">
        <Button
          variant="primary"
          size="md"
          onClick={() => {
            run.reset()
            setAsking(true)
          }}
          data-testid={`count-${props.kind}`}
        >
          {t(`assets.sheet.${props.kind}`)}
        </Button>
      </div>
      {asking && (
        <ConfirmDialog
          open
          title={t(`assets.sheet.confirm.${props.kind}.title`)}
          body={body}
          confirmText={t(`assets.sheet.${props.kind}`)}
          cancelText={t('assets.count.confirm.keep')}
          isLoading={run.isPending}
          onConfirm={() => void confirm()}
          onCancel={() => setAsking(false)}
        />
      )}
    </div>
  )
}
