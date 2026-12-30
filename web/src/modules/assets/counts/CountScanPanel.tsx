/** CountScanPanel — REQ-822 (K7b), REQ-818. The scan field of the count sheet (keyboard-wedge scanner): it keeps the
 *  focus, sends on Enter and is always emptied. A scan made while another is being sent is kept and sent next, in order.
 *  The server keeps the current place; a request with no answer is never repeated (a repeat would count one more). */
import { useEffect, useRef, useState, type RefObject } from 'react'
import { useIntl } from 'react-intl'
import { useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { Banner, type BannerTone } from '@/components/ui/Banner'
import { Field } from '@/components/ui/Field'
import { FormSection } from '@/components/ui/FormSection'
import { assetsQueryKeys } from '../assetsQueryKeys'
import { useNames } from '../assetsNames'
import { assetCountsApi, type CountScanAnswer } from './assetCounts.api'
import { isNoAnswer, sheetErrorId } from './countSheetModel'

type Answer = { kind: 'ok'; answer: CountScanAnswer } | { kind: 'refused'; text: string; error: unknown }

const TONES: Record<CountScanAnswer['outcome'], BannerTone> = {
  location_set: 'success',
  counted: 'success',
  already_counted: 'info',
  surplus_added: 'warning',
}

export function CountScanPanel({
  orderId,
  knownPlaceId,
  onLine,
  inputRef,
}: {
  orderId: string
  /** The place of the caller's last place scan as the entry log tells it (after a reload): null when the log has
   *  none, undefined while the log is not fully loaded, and then nothing is said about the place. */
  knownPlaceId: string | null | undefined
  onLine: (lineNo: number | null) => void
  inputRef: RefObject<HTMLInputElement>
}) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const queryClient = useQueryClient()
  const tenantId = useAuth().session?.tenant_id ?? ''
  const queue = useRef<string[]>([])
  const sending = useRef(false)
  const [text, setText] = useState('')
  const [answer, setAnswer] = useState<Answer | null>(null)
  const [noAnswer, setNoAnswer] = useState<string | null>(null)
  const [scannedPlace, setScannedPlace] = useState<string | null>(null)
  const placeId = scannedPlace ?? knownPlaceId
  const name = useNames([{ location_node: placeId ? [placeId] : [] }])

  useEffect(() => {
    inputRef.current?.focus()
  }, [inputRef])

  async function drain() {
    if (sending.current) return
    sending.current = true
    for (let next = queue.current.shift(); next !== undefined; next = queue.current.shift()) {
      try {
        const res = await assetCountsApi.scan(orderId, next)
        setAnswer({ kind: 'ok', answer: res })
        if (res.location_id) setScannedPlace(res.location_id)
        onLine(res.line?.line_no ?? null)
      } catch (error) {
        onLine(null)
        if (isNoAnswer(error)) {
          setAnswer(null)
          setNoAnswer(next)
        } else setAnswer({ kind: 'refused', text: next, error })
      }
      // Reload the lines and the log; the next scan does not wait for it.
      void queryClient.invalidateQueries({ queryKey: assetsQueryKeys.counts(tenantId) })
    }
    sending.current = false
  }

  function onEnter() {
    const scanned = text
    setText('')
    if (scanned.trim() === '') return
    setNoAnswer(null)
    queue.current.push(scanned)
    void drain()
  }

  function answerLine(a: Answer) {
    if (a.kind === 'refused') {
      return <Banner tone="danger">{t('assets.sheet.scan.refused', { reason: t(sheetErrorId(a.error)), text: a.text })}</Banner>
    }
    const { answer: r } = a
    return (
      <Banner tone={TONES[r.outcome]}>
        {t(`assets.sheet.scan.${r.outcome}`, {
          text: r.scanned_text,
          line: r.line?.line_no ?? '',
          name: r.location_name ?? name('location_node', r.location_id),
        })}
      </Banner>
    )
  }

  return (
    <FormSection title={t('assets.sheet.scan.title')}>
      <div className="lf-form" data-testid="count-scan">
        {/* A wrong place makes every following line wrong: normal text, the name in bold. */}
        {placeId || knownPlaceId === null ? (
          <p className="lf-countplace" data-testid="scan-place">
            {placeId
              ? intl.formatMessage({ id: 'assets.sheet.scan.place' }, { name: <strong key="name">{name('location_node', placeId)}</strong> })
              : t('assets.sheet.scan.noPlace')}
          </p>
        ) : null}
        <Field label={t('assets.sheet.scan.label')} hint={t('assets.sheet.scan.hint')} mono>
          <input
            ref={inputRef}
            autoComplete="off"
            value={text}
            onChange={(e) => setText(e.target.value)}
            onKeyDown={(e) => {
              if (e.key === 'Enter') {
                e.preventDefault()
                onEnter()
              }
            }}
            data-testid="scan-input"
          />
        </Field>
        <div data-testid="scan-answer">
          {noAnswer !== null && <Banner tone="warning">{t('assets.sheet.scan.noAnswer', { text: noAnswer })}</Banner>}
          {answer !== null && answerLine(answer)}
        </div>
      </div>
    </FormSection>
  )
}
