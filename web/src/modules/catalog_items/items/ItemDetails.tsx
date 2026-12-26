/** ItemDetails — T-1402. The details pane of the Items screen: head (code, title, status), Overview, Codes, Related (stock
 *  by location, from the balances read) and History (last stock movements). References show "code - title" through
 *  the reference-label hook, never an id. Item create / edit / retire has no server route yet (see ItemsPage):
 *  the head carries the view-only line instead of buttons. */
import { RecordCodes } from "@/components/record-codes/RecordCodes"
import { useCodesAvailable, useRecordCodes } from "@/hooks/useRecordCodes"
import { useState, type ReactNode } from 'react'
import { useIntl } from 'react-intl'
import { Layers } from 'lucide-react'
import { Link } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { Skeleton } from '@/components/ui/Skeleton'
import { DetailTabs } from '@/components/ui/listDetail'
import { StatusPill } from '@/components/ui/StatusPill'
import { formatDateTimeInZone } from '@/i18n/format'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useReferenceLabels } from '@/lib/references'
import { REFERENCE_MESSAGES } from '@/lib/references/referenceMessages'
import { classifyError } from '@/utils/classifyError'
import { useItemBalances, useItemMovements } from '../CatalogItemsShell'
import { CATALOG_ITEMS_WRITE, STOCK_READ_ATOM } from '../catalogItemsPermissions'
import type { ItemMovementRow } from '../catalogItemsStock.api'
import { causeKey, type ItemRow } from './itemsModel'

const TIME_ZONE = 'Asia/Almaty'

interface FieldItem { key: string; label: string; value: ReactNode; mono?: boolean; full?: boolean; empty?: boolean }

/** A short line inside a tab (nothing to show, no permission, a load failure). */
function Note({ children, testId }: { children: ReactNode; testId?: string }) {
  return <p className="lf-muted" data-testid={testId}>{children}</p>
}

function Fields({ fields }: { fields: FieldItem[] }) {
  return (
    <dl className="lf-reg__fields">
      {fields.map((f) => (
        <div className={f.full ? 'lf-reg__field lf-reg__field--full' : 'lf-reg__field'} key={f.key} data-field={f.key}>
          <dt className="lf-reg__label">{f.label}</dt>
          <dd className={['lf-reg__value', f.mono ? 'lf-reg__value--mono' : '', f.empty ? 'is-empty' : ''].filter(Boolean).join(' ')}>
            {f.empty ? '—' : f.value}
          </dd>
        </div>
      ))}
    </dl>
  )
}

export function ItemDetails(props: { item: ItemRow; initialCodesDialog?: "new" | "pick"; onCodesDialogChange?: (open: boolean) => void }) {
  const { item } = props
  const codesAvailable = useCodesAvailable()
  const codes = useRecordCodes("catalog_item", item.id, codesAvailable)
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id: `catalog_items.items.${id}` }, values)
  const access = useAccess()
  const canStock = access.can(STOCK_READ_ATOM)
  const [tab, setTab] = useState('overview')
  const docTypes = REFERENCE_MESSAGES[useUiLocale()].docType

  const balances = useItemBalances(item.id, canStock)
  const movements = useItemMovements(item.id, canStock)

  const balRows = balances.data?.rows ?? []
  const label = useReferenceLabels([
    {
      catalog_uom: [item.uomId, ...balRows.map((r) => r.unit_ref)].filter(Boolean),
      location_node: [item.defaultLocationId, ...balRows.map((r) => r.location)].filter(Boolean),
      org_unit: balRows.map((r) => r.org_unit),
      catalog_lot: balRows.map((r) => r.lot).filter((l): l is string => !!l),
    },
  ])

  const fields: FieldItem[] = [
    { key: 'code', label: t('field.code'), value: item.code, mono: true, empty: item.code === '' },
    { key: 'title', label: t('field.title'), value: item.name, empty: item.name === '' },
    { key: 'unit', label: t('field.unit'), value: label('catalog_uom', item.uomId), empty: item.uomId === '' },
    { key: 'kind', label: t('field.kind'), value: item.kind === 'material' || item.kind === 'service' ? t(`kind.${item.kind}`) : item.kind, empty: item.kind === '' },
    { key: 'tracking', label: t('field.tracking'), value: t(`tracking.${item.tracking}`) },
    { key: 'defaultLocation', label: t('field.defaultLocation'), value: item.defaultLocationId === '' ? '' : label('location_node', item.defaultLocationId), empty: item.defaultLocationId === '' },
    { key: 'status', label: t('field.status'), value: t(item.active ? 'status.active' : 'status.retired') },
  ]
  if (item.externalRef !== '') fields.push({ key: 'external', label: t('field.externalRef'), value: item.externalRef, mono: true, full: true })

  function forbidden(e: unknown) {
    return classifyError(e) === 'permission-denied'
  }

  function related() {
    if (!canStock || (balances.isError && forbidden(balances.error))) return <Note testId="registry-related-noperm">{t('related.noPermission')}</Note>
    if (balances.isPending) return <Note testId="registry-related-loading">{t('related.loading')}</Note>
    if (balances.isError) return <Note testId="registry-related-error">{t('related.error')}</Note>
    if (balRows.length === 0) return <Note testId="registry-related-empty">{t('related.empty')}</Note>
    return (
      <>
        <div className="lf-reg__body lf-table-wrap">
        <table className="lf-table lf-table--compact lf-table--rel" data-testid="registry-related">
          <thead>
            <tr>
              <th scope="col">{t('rel.location')}</th>
              <th scope="col">{t('rel.orgUnit')}</th>
              <th scope="col">{t('rel.lot')}</th>
              <th scope="col" className="is-num">{t('rel.quantity')}</th>
            </tr>
          </thead>
          <tbody>
            {balRows.map((r, i) => (
              <tr key={`${r.location}|${r.org_unit}|${r.lot ?? ''}|${r.unit_ref}|${i}`}>
                <td>{label('location_node', r.location)}</td>
                <td>{label('org_unit', r.org_unit)}</td>
                <td>{r.lot ? label('catalog_lot', r.lot) : ''}</td>
                <td className="is-num mono">
                  {r.quantity} {label('catalog_uom', r.unit_ref)}
                </td>
              </tr>
            ))}
          </tbody>
        </table>
        </div>
        {balances.data?.next_cursor && <Note testId="registry-related-more">{t('related.more')}</Note>}
      </>
    )
  }

  /** The cause once, the document type only when it differs from the cause, then the document number. */
  function historyText(m: ItemMovementRow) {
    const cause = t(`cause.${causeKey(m.cause)}`)
    const type = m.document_type ? (docTypes[m.document_type] ?? m.document_type) : null
    const parts = [type && type !== cause ? type : null, m.document_number || null].filter(Boolean)
    return (
      <>
        {cause}
        {parts.length > 0 ? <span className="lf-reg__who"> · {parts.join(' · ')}</span> : null}
      </>
    )
  }

  function history() {
    if (!canStock || (movements.isError && forbidden(movements.error))) return <Note testId="registry-history-noperm">{t('history.noPermission')}</Note>
    if (movements.isPending) return <Note testId="registry-history-loading">{t('history.loading')}</Note>
    if (movements.isError) return <Note testId="registry-history-error">{t('history.error')}</Note>
    const rows = movements.data.rows
    if (rows.length === 0) return <Note testId="registry-history-empty">{t('history.empty')}</Note>
    return (
      <ol className="lf-reg__history" data-testid="registry-history">
        {rows.map((m) => (
          <li key={m.entry_id}>
            <time dateTime={m.event_time ?? undefined}>{formatDateTimeInZone(m.event_time, { timeZone: TIME_ZONE, locale: intl.locale })}</time>
            <span>{historyText(m)}</span>
          </li>
        ))}
      </ol>
    )
  }

  const tabs = [
    { id: 'overview', label: t('sec.overview'), panel: <div data-testid="registry-section-overview"><Fields fields={fields} /></div> },
    ...(codesAvailable
      ? [{
          id: 'codes',
          label: t('sec.codes'),
          count: codes.data?.rows.length,
          panel: <RecordCodes targetType="catalog_item" targetId={item.id} targetActive={item.active} data={codes} initialDialog={props.initialCodesDialog} onDialogChange={props.onCodesDialogChange} />,
        }]
      : []),
    { id: 'related', label: t('sec.related'), count: canStock && balances.data ? balRows.length : undefined, panel: related() },
    { id: 'history', label: t('sec.history'), count: canStock && movements.data ? movements.data.rows.length : undefined, panel: history() },
  ]

  return (
    <div data-testid="item-details">
      <DetailHeader
        title={item.code === '' ? item.name : `${item.code} ${item.name}`}
        status={
          <StatusPill tone={item.active ? 'success' : 'neutral'} glyph={item.active ? 'dot' : 'ring'}>
            {t(item.active ? 'status.active' : 'status.retired')}
          </StatusPill>
        }
      />
      <p className="lf-muted" data-testid="registry-reason">
        {t(access.can(CATALOG_ITEMS_WRITE) ? 'viewOnly' : 'viewOnlyNoCreate')}{' '}
        <Link className="lf-link" to="/admin/import" data-testid="registry-import-link">
          {t('importLink')}
        </Link>
      </p>
      {/* the tab list of the RECORD is named after the record's own sections, not after the list of rows */}
      <DetailTabs tabs={tabs} selected={tab} onChange={setTab} aria-label={t('tabs')} />
    </div>
  )
}

function Blank(props: { title: string; text: string }) {
  return <EmptyState icon={<Layers className="lf-icon lf-empty__icon" aria-hidden="true" />} title={props.title} text={props.text} data-testid="registry-blank" />
}

/** The record pane while its read is pending: the head of the record and its field rows, so the pane keeps
 *  the shape it has when the record is open (the registry skeleton it replaces). */
export function ItemDetailsSkeleton() {
  return (
    <section className="lf-reg__section" aria-busy="true" data-testid="registry-details-loading">
      <div className="lf-reg__sechead">
        <Skeleton width="45%" />
      </div>
      <div className="lf-reg__skel lf-reg__skel--fields">
        {Array.from({ length: 6 }, (_, i) => (
          <div key={i}>
            <Skeleton />
            <Skeleton />
          </div>
        ))}
      </div>
    </section>
  )
}

export function ItemNotFound() {
  const intl = useIntl()
  return (
    <Blank
      title={intl.formatMessage({ id: 'catalog_items.items.notFound.title' })}
      text={intl.formatMessage({ id: 'catalog_items.items.notFound.text' })}
    />
  )
}

export function ItemBlank() {
  const intl = useIntl()
  return (
    <Blank
      title={intl.formatMessage({ id: 'catalog_items.items.blank.title' })}
      text={intl.formatMessage({ id: 'catalog_items.items.blank.text' })}
    />
  )
}
