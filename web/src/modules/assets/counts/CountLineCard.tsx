/** CountLineCard — REQ-822 (K7b). One line of the count sheet. A fixed or intangible line has three states (not counted,
 *  found, not found: two buttons, none pressed at the start); any other line takes a whole number. "Differs from the
 *  book" opens on demand; an empty value means "as in the book". The server replaces the whole input of a line, so every
 *  save sends all its values, and no input of the line takes a change while a save is in flight. Without `editable` the
 *  line is read only. */
import { useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { Check } from 'lucide-react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { StatusPill } from '@/components/ui/StatusPill'
import { formatQuantity } from '@/lib/formatQuantity'
import type { ReferenceType } from '@/lib/references/referenceLabel'
import { assetCountsApi, type CountLine, type CountLineInput } from './assetCounts.api'
import { CONDITIONS, hasObserved, isFoundLine, isWhole, lineBody, observedOf, sheetErrorId, type Observed } from './countSheetModel'
import { useAssetCountsWrite } from './useAssetCountsWrite'
import type { CountPickers } from './useCountSheet'

export type LineMark = 'scanned' | 'uncounted' | null

export interface CountLineCardProps {
  orderId: string
  line: CountLine
  editable: boolean
  mark: LineMark
  pickers: CountPickers
  name: (type: ReferenceType, id: string | null | undefined) => string
  /** Called when a Found or Not found save is answered, unless the person has moved to another control. */
  onAnswered?: () => void
}

export function CountLineCard({ orderId, line, editable, mark, pickers, name, onAnswered }: CountLineCardProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const root = useRef<HTMLLIElement | null>(null)
  const byFound = isFoundLine(line.asset_kind)
  const counted = line.counted_quantity
  const stored = observedOf(line)
  const storedKey = JSON.stringify([stored, counted])
  const [observed, setObserved] = useState<Observed>(stored)
  const [quantity, setQuantity] = useState(counted ?? '')
  const [invalid, setInvalid] = useState(false)
  const [open, setOpen] = useState(false)
  // What the server holds wins when it changes (another device, a scan).
  useEffect(() => {
    setObserved(observedOf(line))
    setQuantity(line.counted_quantity ?? '')
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [storedKey])
  useEffect(() => {
    if (mark === 'uncounted') root.current?.scrollIntoView?.({ block: 'center' })
  }, [mark])
  const write = useAssetCountsWrite((body: CountLineInput) => assetCountsApi.recordLine(orderId, line.line_no, body))

  const save = (next: Observed, found?: boolean, qty?: string) =>
    write.submit(lineBody(found === undefined ? { quantity: qty ?? '' } : { found }, next))

  /** Found / Not found: the next wedge scan goes to the scan field again. */
  async function answer(found: boolean) {
    await save(observed, found)
    const at = document.activeElement
    if (at === null || at === document.body || root.current?.contains(at)) onAnswered?.()
  }

  function commitQuantity() {
    if (quantity === (counted ?? '')) return setInvalid(false)
    if (!isWhole(quantity)) return setInvalid(true)
    setInvalid(false)
    void save(observed, undefined, quantity)
  }

  /** A changed "differs" value: saved at once on a counted line, else kept for the save that counts the line. */
  function change(patch: Partial<Observed>) {
    const next = { ...observed, ...patch }
    setObserved(next)
    if (counted === null) return
    if (byFound) void save(next, counted === '1')
    else void save(next, undefined, counted)
  }

  const title = line.name ?? line.description ?? ''
  const bookPlace = name('location_node', line.book_location_id)
  const bookResponsible = name('org_employee', line.book_material_responsible_id)
  const bookUser = name('org_employee', line.book_actual_user_id)
  const asInBook = (v: string) => v || t('assets.sheet.line.asInBook')

  const differences: [string, string][] = []
  if (stored.location) differences.push([t('assets.sheet.field.place'), name('location_node', stored.location)])
  if (stored.responsible) differences.push([t('assets.sheet.field.responsible'), name('org_employee', stored.responsible)])
  if (stored.user) differences.push([t('assets.sheet.field.user'), name('org_employee', stored.user)])
  if (stored.condition) differences.push([t('assets.sheet.field.condition'), t(`assets.sheet.condition.${stored.condition}`)])

  // A line not found differs in nothing; what was typed before stays on the line and returns with "Found".
  const notFound = byFound && counted === '0'
  if (notFound) differences.length = 0
  const check = <Check className="lf-icon" aria-hidden="true" />

  const resultText =
    counted === null
      ? t('assets.sheet.line.notCounted')
      : byFound
        ? t(counted === '1' ? 'assets.sheet.line.found' : 'assets.sheet.line.notFound')
        : t('assets.sheet.line.countedQuantity', { quantity: formatQuantity(counted) })

  return (
    <li ref={root} className="lf-countline" data-marked={mark ?? undefined} data-testid={`count-line-${line.line_no}`}>
      <div className="lf-countline__head">
        <span className="lf-hint mono">{t('assets.sheet.line.no', { line: line.line_no })}</span>
        <strong>{title}</strong>
        {line.inventory_number && <span className="mono">{line.inventory_number}</span>}
        {line.kind === 'surplus' && <StatusPill tone="warning" glyph="triangle">{t('assets.sheet.line.surplus')}</StatusPill>}
        {mark === 'scanned' && <StatusPill tone="info" glyph="dot">{t('assets.sheet.line.lastScanned')}</StatusPill>}
        {mark === 'uncounted' && <StatusPill tone="danger" glyph="triangle">{t('assets.sheet.line.notCountedMark')}</StatusPill>}
      </div>
      <div className="lf-hint">
        {[
          line.book_location_id ? t('assets.sheet.line.bookPlace', { name: bookPlace }) : '',
          !byFound && line.book_quantity !== null ? t('assets.sheet.line.book', { quantity: formatQuantity(line.book_quantity) }) : '',
        ]
          .filter(Boolean)
          .join(' · ')}
      </div>
      {write.error !== null && <Banner tone="danger">{t(sheetErrorId(write.error))}</Banner>}
      {!editable ? (
        <>
          <div data-testid={`line-result-${line.line_no}`}>{resultText}</div>
          {differences.length > 0 && (
            <div className="lf-hint">{`${t('assets.sheet.line.differs')}: ${differences.map(([k, v]) => `${k}: ${v}`).join('; ')}`}</div>
          )}
        </>
      ) : (
        <>
          {byFound ? (
            <div className="lf-btn-row">
              <Button variant="secondary" icon={counted === '1' ? check : undefined} pressed={counted === '1'} disabled={write.isPending} onClick={() => void answer(true)} data-testid={`line-found-${line.line_no}`}>
                {t('assets.sheet.line.found')}
              </Button>
              <Button variant="secondary" icon={counted === '0' ? check : undefined} pressed={counted === '0'} disabled={write.isPending} onClick={() => void answer(false)} data-testid={`line-not-found-${line.line_no}`}>
                {t('assets.sheet.line.notFound')}
              </Button>
              {counted === null && <span className="lf-hint">{t('assets.sheet.line.notCounted')}</span>}
            </div>
          ) : (
            <Field label={t('assets.sheet.line.quantity')} mono width="s" error={invalid ? t('assets.sheet.line.quantityInvalid') : undefined}>
              <input
                inputMode="numeric"
                value={quantity}
                disabled={write.isPending}
                onChange={(e) => setQuantity(e.target.value)}
                onBlur={commitQuantity}
                onKeyDown={(e) => {
                  if (e.key === 'Enter') commitQuantity()
                }}
                data-testid={`line-quantity-${line.line_no}`}
              />
            </Field>
          )}
          {!notFound && (
            <>
              <div className="lf-btn-row">
                <Button variant="ghost" size="sm" aria-expanded={open} onClick={() => setOpen((o) => !o)} data-testid={`line-differs-${line.line_no}`}>
                  {t('assets.sheet.line.differs')}
                </Button>
                {!open && differences.length > 0 && <span className="lf-hint">{differences.map(([k, v]) => `${k}: ${v}`).join('; ')}</span>}
              </div>
              {open && (
                <div className="lf-form">
                  {line.asset_kind !== 'intangible' && (
                    <RefPicker
                      label={t('assets.sheet.field.place')}
                      value={observed.location || null}
                      onChange={(v) => change({ location: v ?? '' })}
                      disabled={write.isPending}
                      options={pickers.places}
                      placeholder={asInBook(bookPlace)}
                      data-testid={`line-place-${line.line_no}`}
                    />
                  )}
                  <RefPicker
                    label={t('assets.sheet.field.responsible')}
                    value={observed.responsible || null}
                    onChange={(v) => change({ responsible: v ?? '' })}
                    disabled={write.isPending}
                    options={pickers.people}
                    placeholder={asInBook(bookResponsible)}
                    data-testid={`line-responsible-${line.line_no}`}
                  />
                  <RefPicker
                    label={t('assets.sheet.field.user')}
                    value={observed.user || null}
                    onChange={(v) => change({ user: v ?? '' })}
                    disabled={write.isPending}
                    options={pickers.people}
                    placeholder={asInBook(bookUser)}
                    data-testid={`line-user-${line.line_no}`}
                  />
                  <Select
                    label={t('assets.sheet.field.condition')}
                    value={observed.condition}
                    onChange={(v) => change({ condition: v })}
                    disabled={write.isPending}
                    options={CONDITIONS.map((c) => ({ value: c, label: t(`assets.sheet.condition.${c}`) }))}
                    placeholder={t('assets.sheet.line.asInBook')}
                    data-testid={`line-condition-${line.line_no}`}
                  />
                  {counted === null && hasObserved(observed) && <p className="lf-hint">{t('assets.sheet.line.saveFirst')}</p>}
                </div>
              )}
            </>
          )}
        </>
      )}
    </li>
  )
}
