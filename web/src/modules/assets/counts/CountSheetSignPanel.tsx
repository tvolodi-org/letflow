/** CountSheetSignPanel — REQ-822 (K7b). The paper signatures of the closed sheet: the people who must sign, each with a
 *  tick, and one action for all. The list needs every line (the material responsible people), so it loads all pages. */
import { useEffect, useState } from 'react'
import { useIntl } from 'react-intl'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { FormSection } from '@/components/ui/FormSection'
import { useToast } from '@/hooks/useToast'
import { useNames } from '../assetsNames'
import { assetCountsApi, type AssetCountOrder } from './assetCounts.api'
import { sheetErrorId, sheetSigners } from './countSheetModel'
import { useAssetCountsWrite } from './useAssetCountsWrite'
import type { useCountLines } from './useCountSheet'

export function CountSheetSignPanel({ order, lines }: { order: AssetCountOrder; lines: ReturnType<typeof useCountLines> }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const toast = useToast()
  const { query, rows } = lines
  const { hasNextPage, isFetchingNextPage, isError, fetchNextPage } = query
  useEffect(() => {
    if (hasNextPage && !isFetchingNextPage && !isError) void fetchNextPage()
  }, [hasNextPage, isFetchingNextPage, isError, fetchNextPage])
  const complete = query.isSuccess && !hasNextPage
  const signers = complete ? sheetSigners(order, rows) : []
  const name = useNames([{ org_employee: signers.map((s) => s.id) }])
  const [ticked, setTicked] = useState<string[]>([])
  const [asking, setAsking] = useState(false)
  const write = useAssetCountsWrite((ids: string[]) => assetCountsApi.markSheetSigned(order.id, ids))
  const all = complete && signers.every((s) => ticked.includes(s.id))

  async function confirm() {
    const res = await write.submit(signers.map((s) => s.id))
    setAsking(false)
    if (res.ok) toast.success(t('assets.sheet.toast.sheetSigned'))
  }

  return (
    <FormSection title={t('assets.sheet.sign.title')}>
      <div className="lf-form" data-testid="count-sign">
        {write.error !== null && <Banner tone="danger">{t(sheetErrorId(write.error))}</Banner>}
        {!complete ? (
          <p className="lf-hint">{t('assets.sheet.sign.loading')}</p>
        ) : (
          <>
            <p className="lf-hint">{t('assets.sheet.sign.hint')}</p>
            {signers.map((s) => (
              <Checkbox
                key={s.id}
                label={`${name('org_employee', s.id)}, ${t(`assets.sheet.sign.role.${s.role}`)}`}
                checked={ticked.includes(s.id)}
                onChange={(on) => setTicked((xs) => (on ? [...xs, s.id] : xs.filter((x) => x !== s.id)))}
                data-testid={`signer-${s.id}`}
              />
            ))}
          </>
        )}
        <div className="lf-form__actions">
          <Button
            variant="primary"
            disabled={!all}
            aria-describedby={all ? undefined : 'count-sign-reason'}
            onClick={() => {
              write.reset()
              setAsking(true)
            }}
            data-testid="count-mark-signed"
          >
            {t('assets.sheet.markSigned')}
          </Button>
          {!all && (
            <span className="lf-hint" id="count-sign-reason">
              {t('assets.sheet.sign.needAll')}
            </span>
          )}
        </div>
      </div>
      {asking && (
        <ConfirmDialog
          open
          title={t('assets.sheet.confirm.sign.title')}
          body={t('assets.sheet.confirm.sign.body')}
          confirmText={t('assets.sheet.markSigned')}
          cancelText={t('assets.count.confirm.keep')}
          isLoading={write.isPending}
          onConfirm={() => void confirm()}
          onCancel={() => setAsking(false)}
        />
      )}
    </FormSection>
  )
}
