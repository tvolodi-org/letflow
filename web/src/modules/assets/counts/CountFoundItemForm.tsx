/** CountFoundItemForm — REQ-822 (K7b). Add a found item that has no line: the asset card or, when there is no card, a
 *  description; then place, responsible person, user, condition, and a quantity for low-value items and descriptions. */
import { useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { useQueryClient } from '@tanstack/react-query'
import { useAuth } from '@/auth/AuthContext'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { FormActions, FormSection } from '@/components/ui/FormSection'
import { RefPicker } from '@/components/ui/RefPicker'
import { Select } from '@/components/ui/Select'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { useToast } from '@/hooks/useToast'
import { anyPickerTruncated, usePickerState } from '../assetsPickers'
import { assetsQueryKeys } from '../assetsQueryKeys'
import { assetCountsApi, type AssetCountOrder, type CountSurplusInput } from './assetCounts.api'
import { fieldOf } from './assetCountsModel'
import { CONDITIONS, isNoAnswer, isWhole, sheetErrorId } from './countSheetModel'
import { useAssetCountsWrite } from './useAssetCountsWrite'
import { useCountPickers } from './useCountSheet'

const EMPTY = { card: '', description: '', location: '', responsible: '', user: '', condition: '', quantity: '' }

export function CountFoundItemForm({ order }: { order: AssetCountOrder }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const toast = useToast()
  const queryClient = useQueryClient()
  const tenantId = useAuth().session?.tenant_id ?? ''
  const [open, setOpen] = useState(false)
  const [f, setF] = useState(EMPTY)
  const [problem, setProblem] = useState<'item' | 'place' | 'quantity' | null>(null)
  const [noAnswer, setNoAnswer] = useState(false)
  /** The Add button is disabled while it saves, so the browser puts the focus on the body; it comes back. */
  const [focusAdd, setFocusAdd] = useState(false)
  const formRef = useRef<HTMLDivElement>(null)
  const set = (patch: Partial<typeof EMPTY>) => {
    setF((x) => ({ ...x, ...patch }))
    setProblem(null)
    setNoAnswer(false)
  }
  const cards = usePickerState('assets_card', [], open)
  const pickers = useCountPickers(open)
  const write = useAssetCountsWrite((body: CountSurplusInput) => assetCountsApi.addSurplus(order.id, body))

  useEffect(() => {
    if (write.isPending || !focusAdd) return
    setFocusAdd(false)
    formRef.current?.querySelector<HTMLButtonElement>('[data-testid="found-add"]')?.focus()
  }, [write.isPending, focusAdd])

  if (!open) {
    return (
      <div className="lf-form__actions">
        <Button variant="secondary" size="sm" onClick={() => setOpen(true)} data-testid="found-show">
          {t('assets.sheet.add.show')}
        </Button>
      </div>
    )
  }

  const card = cards.options.find((o) => o.value === f.card)
  const kind = f.card ? String(card?.fields?.['kind'] ?? '') : ''
  const intangible = kind === 'intangible'
  const needsQuantity = f.card === '' || kind === 'low_value'
  const needsPlace = f.card !== '' && !intangible

  async function add() {
    if (f.card === '' && f.description.trim() === '') return setProblem('item')
    if (needsPlace && f.location === '') return setProblem('place')
    if (needsQuantity && (!isWhole(f.quantity) || f.quantity === '0')) return setProblem('quantity')
    setNoAnswer(false)
    setFocusAdd(true)
    const res = await write.submit({
      ...(f.card ? { asset_id: f.card } : { description: f.description }),
      ...(needsQuantity ? { counted_quantity: f.quantity } : {}),
      ...(!intangible && f.location ? { observed_location_id: f.location } : {}),
      ...(f.responsible ? { observed_material_responsible_id: f.responsible } : {}),
      ...(f.user ? { observed_actual_user_id: f.user } : {}),
      ...(f.condition ? { condition: f.condition } : {}),
    })
    if (res.ok) {
      toast.success(t('assets.sheet.toast.added'))
      setF(EMPTY)
    } else if (res.error !== null && isNoAnswer(res.error)) {
      // The item may have been added: the person checks the lines before adding it again.
      setNoAnswer(true)
    }
  }

  const failed = cards.status === 'error' || pickers.failed
  const field = fieldOf(write.error)
  const status = (write.error as { status?: unknown } | null | undefined)?.status
  // A 404 of a chosen card is the card, not the count: the count stands on the screen.
  const cardGone = f.card !== '' && status === 404
  const errorText = write.error !== null ? t(cardGone ? 'assets.sheet.add.cardNotFound' : sheetErrorId(write.error)) : null
  const serverAt = (...names: string[]) => (field !== null && names.includes(field) && errorText !== null ? errorText : undefined)
  return (
    <FormSection title={t('assets.sheet.add.title')}>
      <div className="lf-form" data-testid="found-form" ref={formRef}>
        {noAnswer ? (
          <Banner tone="warning">{t('assets.sheet.add.noAnswer')}</Banner>
        ) : errorText !== null ? (
          <Banner tone="danger">{errorText}</Banner>
        ) : null}
        {failed && (
          <Banner
            tone="danger"
            action={
              <Button variant="secondary" size="sm" onClick={() => void queryClient.invalidateQueries({ queryKey: assetsQueryKeys.optionsAll(tenantId) })}>
                {t('assets.count.retry')}
              </Button>
            }
          >
            {t('assets.sheet.pickers.error')}
          </Banner>
        )}
        {anyPickerTruncated(cards.options, ...pickers.truncated) && <TruncatedNotice messageId="assets.pickers.truncated" count={MAX_ROWS} />}
        <RefPicker
          label={t('assets.sheet.add.card')}
          value={f.card || null}
          onChange={(v) => set({ card: v ?? '' })}
          options={cards.options
            .filter((o) => order.kinds.includes(String(o.fields?.['kind'] ?? '')))
            .map((o) => ({ value: o.value, name: o.name ?? o.label, code: o.code }))}
          error={problem === 'item' ? t('assets.sheet.add.needItem') : serverAt('asset_id')}
          optional
          data-testid="found-card"
        />
        {f.card === '' && (
          <Field label={t('assets.sheet.add.description')} error={serverAt('description')}>
            <input value={f.description} maxLength={500} onChange={(e) => set({ description: e.target.value })} data-testid="found-description" />
          </Field>
        )}
        {!intangible && (
          <RefPicker
            label={t('assets.sheet.field.place')}
            value={f.location || null}
            onChange={(v) => set({ location: v ?? '' })}
            options={pickers.places}
            error={problem === 'place' ? t('assets.sheet.add.needPlace') : serverAt('observed_location_id')}
            optional={!needsPlace}
            data-testid="found-place"
          />
        )}
        <RefPicker label={t('assets.sheet.field.responsible')} optional value={f.responsible || null} onChange={(v) => set({ responsible: v ?? '' })} options={pickers.people} data-testid="found-responsible" />
        <RefPicker label={t('assets.sheet.field.user')} optional value={f.user || null} onChange={(v) => set({ user: v ?? '' })} options={pickers.people} data-testid="found-user" />
        <Select
          label={t('assets.sheet.field.condition')}
          optional
          value={f.condition}
          onChange={(v) => set({ condition: v })}
          options={CONDITIONS.map((c) => ({ value: c, label: t(`assets.sheet.condition.${c}`) }))}
          placeholder={t('assets.count.form.select')}
          data-testid="found-condition"
        />
        {needsQuantity && (
          <Field
            label={t('assets.sheet.add.quantity')}
            mono
            width="s"
            error={problem === 'quantity' ? t('assets.sheet.add.quantityInvalid') : serverAt('counted_quantity')}
          >
            <input inputMode="numeric" value={f.quantity} onChange={(e) => set({ quantity: e.target.value })} data-testid="found-quantity" />
          </Field>
        )}
        <FormActions
          primary={
            <Button variant="secondary" loading={write.isPending} onClick={() => void add()} data-testid="found-add">
              {t('assets.sheet.add.submit')}
            </Button>
          }
          secondary={
            <Button
              variant="ghost"
              onClick={() => {
                setOpen(false)
                setF(EMPTY)
                setProblem(null)
                setNoAnswer(false)
                write.reset()
              }}
            >
              {t('assets.sheet.add.hide')}
            </Button>
          }
        />
      </div>
    </FormSection>
  )
}
