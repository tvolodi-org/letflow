/** ItemCreateForm — REQ-963. The create form of ONE item, drawn in the right pane of the Items ListDetail (never a
 *  dialog; the module does the same for its lots). The required fields are checked before sending and named; the code
 *  carries the shared hint that it cannot be changed after saving BEFORE saving. The pickers are plain lists of the
 *  active units and places (the shared search-and-choose picker does not exist yet, REQ-964); an option reads
 *  "code - name", never a record id. The save posts `POST /items` with the idempotency key of the module hook. */
import { useEffect, useMemo, useState, type FormEvent } from 'react'
import { useIntl } from 'react-intl'
import { X } from 'lucide-react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { Field } from '@/components/ui/Field'
import { FormActions, FormRow, FormSection } from '@/components/ui/FormSection'
import { Select } from '@/components/ui/Select'
import { labelOfRecord, type ReferenceType } from '@/lib/references'
import type { EntityRecord } from '@/types/api'
import { catalogItemsApi } from '../catalogItems.api'
import { useCatalogItemsWrite } from '../useCatalogItemsWrite'
import { reasonOf } from '../catalogItemsModel'
import {
  EMPTY_ITEM_FORM, ITEM_KINDS, TRACKING_POLICIES, checkItemForm, itemBodyForCreate, itemRefusal,
  type ItemForm, type ItemFormField,
} from './itemsModel'

interface Props {
  units: EntityRecord[]
  places: EntityRecord[]
  /** The id of the new item and the toast text, after an accepted answer. */
  onSaved: (id: string | null, message: string) => void
  onClose: () => void
  onDirtyChange: (dirty: boolean) => void
}

/** "code - name" of a unit or a place (the picker shows both; the shared label of a unit is the code alone). */
function optionLabel(type: ReferenceType, r: EntityRecord): string {
  const code = typeof r.field_values['code'] === 'string' ? r.field_values['code'] : ''
  const name = typeof r.field_values['name'] === 'string' ? r.field_values['name'] : ''
  if (code && name && code !== name) return `${code} - ${name}`
  return code || name || labelOfRecord(type, r) || ''
}

export function ItemCreateForm({ units, places, onSaved, onClose, onDirtyChange }: Props) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id: `catalog_items.items.${id}` }, values)
  const [form, setForm] = useState<ItemForm>(EMPTY_ITEM_FORM)
  const [checked, setChecked] = useState(false)
  const write = useCatalogItemsWrite<Record<string, string>>((body, key) =>
    catalogItemsApi.createItem(body as unknown as Parameters<typeof catalogItemsApi.createItem>[0], key),
  )
  const dirty = (Object.keys(EMPTY_ITEM_FORM) as (keyof ItemForm)[]).some((k) => form[k] !== EMPTY_ITEM_FORM[k])
  useEffect(() => onDirtyChange(dirty), [dirty, onDirtyChange])
  const set = (k: keyof ItemForm) => (v: string) => setForm((f) => ({ ...f, [k]: v }))

  const unitOptions = useMemo(
    () => units.map((r) => ({ value: r.record_id, label: optionLabel('catalog_uom', r) })),
    [units],
  )
  const placeOptions = useMemo(
    () => places.map((r) => ({ value: r.record_id, label: optionLabel('location_node', r) })),
    [places],
  )

  const problems = checkItemForm(form)
  const fieldName: Record<ItemFormField, string> = {
    code: t('field.code'), name: t('field.title'), uom: t('field.unit'),
    density: t('form.density'), mass: t('form.mass'), volume: t('form.volume'),
  }
  const localError = (k: ItemFormField) =>
    checked && problems[k] ? t(`form.error.${problems[k]}`, { field: fieldName[k] }) : undefined

  const refusal = write.error ? itemRefusal(reasonOf(write.error)) : null
  const refusalText = refusal ? intl.formatMessage({ id: refusal.messageId }, { field: refusal.field ? (fieldName as Record<string, string>)[refusal.field] ?? t('field.defaultLocation') : '' }) : undefined
  const under = (k: ItemFormField | 'location') => (refusal?.field === k ? refusalText : undefined)
  const banner = refusal && !refusal.field ? refusalText : undefined

  async function submit(e?: FormEvent) {
    e?.preventDefault()
    setChecked(true)
    if (Object.keys(problems).length > 0) return
    const result = await write.submit(itemBodyForCreate(form))
    if (result === 'ok') onSaved(write.lastId(), t('form.created', { code: form.code.trim() }))
  }

  const title = t('form.title')
  return (
    <section className="lf-card" data-testid="item-create-panel">
      <DetailHeader
        title={title}
        actions={
          <Button variant="ghost" size="sm" iconOnly label={t('form.close')} icon={<X className="lf-icon" aria-hidden="true" />} onClick={onClose} data-testid="item-create-close" />
        }
      />
      <div className="lf-card__body">
        <form className="lf-form" aria-label={title} onSubmit={(e) => void submit(e)} noValidate>
          {banner && <Banner tone="danger">{banner}</Banner>}
          {checked && Object.keys(problems).length > 0 && (
            <Banner tone="danger">{t('form.error.missing')}</Banner>
          )}
          <FormSection>
            <FormRow>
              <Field label={t('field.code')} mono permanent width="m" error={localError('code') ?? under('code')}>
                <input name="item-code" autoComplete="off" value={form.code} onChange={(e) => set('code')(e.target.value)} />
              </Field>
              <Field label={t('field.title')} error={localError('name') ?? under('name')}>
                <input name="item-name" autoComplete="off" value={form.name} onChange={(e) => set('name')(e.target.value)} />
              </Field>
            </FormRow>
            <FormRow>
              <Select
                name="item-unit"
                label={t('field.unit')}
                value={form.uom}
                options={unitOptions}
                placeholder={t('form.choose')}
                onChange={set('uom')}
                error={localError('uom') ?? under('uom')}
                emptyState={{ text: t('form.noUnit.title'), reason: t('form.noUnit.text') }}
              />
              <Select
                name="item-kind"
                label={t('field.kind')}
                value={form.kind}
                options={ITEM_KINDS.map((k) => ({ value: k, label: t(`kind.${k}`) }))}
                onChange={set('kind')}
              />
            </FormRow>
            <FormRow>
              <Select
                name="item-tracking"
                label={t('field.tracking')}
                optional
                value={form.tracking}
                options={TRACKING_POLICIES.map((p) => ({ value: p, label: t(`tracking.${p}`) }))}
                onChange={set('tracking')}
              />
              <Select
                name="item-location"
                label={t('field.defaultLocation')}
                optional
                value={form.location}
                options={placeOptions}
                placeholder={t('form.choose')}
                onChange={set('location')}
                error={under('location')}
              />
            </FormRow>
          </FormSection>
          <FormSection title={t('form.more')}>
            <FormRow>
              <Field label={t('form.density')} optional mono width="s" error={localError('density') ?? under('density')}>
                <input name="item-density" inputMode="decimal" autoComplete="off" value={form.density} onChange={(e) => set('density')(e.target.value)} />
              </Field>
              <Field label={t('form.mass')} optional mono width="s" error={localError('mass') ?? under('mass')}>
                <input name="item-mass" inputMode="decimal" autoComplete="off" value={form.mass} onChange={(e) => set('mass')(e.target.value)} />
              </Field>
              <Field label={t('form.volume')} optional mono width="s" error={localError('volume') ?? under('volume')}>
                <input name="item-volume" inputMode="decimal" autoComplete="off" value={form.volume} onChange={(e) => set('volume')(e.target.value)} />
              </Field>
            </FormRow>
          </FormSection>
          <FormActions
            dirty={dirty}
            saving={write.isPending}
            primary={<Button type="submit" variant="primary" disabled={write.isPending} data-testid="item-create-save">{t('form.save')}</Button>}
            secondary={<Button type="button" variant="secondary" onClick={onClose} data-testid="item-create-cancel">{t('form.cancel')}</Button>}
          />
        </form>
      </div>
    </section>
  )
}
