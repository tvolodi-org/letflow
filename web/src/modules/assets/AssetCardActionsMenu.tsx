/** AssetCardActionsMenu — T-1880 / D-135. The "Actions" menu of an asset card, on the card panel and on each row of the
 *  card list: Commission, Change responsible, Hand over, Write off. Each item opens the document form with the card as
 *  its line (`documents/new?kind=&asset=`). The menu itself is the shared `RowMenu` (T-5434): this file only says which
 *  actions the card has. The card's facts are read only while the menu is open (a list of 100 rows makes no call until
 *  a menu opens). Without AssetsPost nothing is rendered. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { useNavigate } from 'react-router-dom'
import { useAccess } from '@/auth/access/useAccess'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { RowMenu, type RowMenuItem } from '@/components/ui/RowMenu'
import type { EntityRecord } from '@/types/api'
import { ASSETS_POST } from './assetsPermissions'
import { MAINTENANCE_MODULE_ID, MAINTENANCE_REQUEST_CREATE } from './maintenanceCardAction'
import { textOf } from './assetsModel'
import { CARD_ACTIONS, cardActionState, newDocumentHref } from './cardActions'
import { useCardFacts } from './AssetsShell'

export interface AssetCardActionsMenuProps {
  card: EntityRecord
  /** Row variant: an icon-only trigger that names the card. */
  size?: 'sm'
  /** Opens at once (harness screenshots). */
  initialOpen?: boolean
}

export function AssetCardActionsMenu({ card, size, initialOpen = false }: AssetCardActionsMenuProps) {
  const { can } = useAccess()
  const { data: installed } = useInstalledModules()
  // REQ-898: the action of the maintenance module is shown to a holder of MaintenanceRequestCreate even without
  // AssetsPost (the module may be installed in a tenant whose users do not post documents).
  const canReport = can(MAINTENANCE_REQUEST_CREATE) && (installed ?? []).some((m) => m.module_id === MAINTENANCE_MODULE_ID)
  if (!can(ASSETS_POST) && !canReport) return null
  return <Menu card={card} size={size} initialOpen={initialOpen} />
}

function Menu({ card, size, initialOpen }: { card: EntityRecord; size?: 'sm'; initialOpen: boolean }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const navigate = useNavigate()
  const [open, setOpen] = useState(initialOpen)
  const facts = useCardFacts(card, open)
  const id = card.record_id
  const row = size === 'sm'

  const items: RowMenuItem[] = []
  for (const a of CARD_ACTIONS) {
    const state = cardActionState(a.id, facts)
    // REQ-898: an action of another module is not rendered at all when its rule refuses it.
    if (!state.allowed && state.hidden) continue
    const kind = a.kind
    items.push({
      id: a.id,
      label: t(a.labelId),
      testId: `card-action-${a.id}`,
      lockedReason: state.allowed ? undefined : t(state.reasonId),
      // An action of another module leaves this module: it is a real link to its own screen.
      href: a.href?.(id),
      onSelect: kind == null ? undefined : () => navigate(newDocumentHref(kind, [id])),
      danger: a.id === 'writeoff',
    })
  }

  return (
    <RowMenu
      items={items}
      row={row ? textOf(card, 'inventory_number') : undefined}
      text={t('assets.cardActions.menu')}
      testId={row ? `card-actions-${id}` : `card-actions-panel-${id}`}
      initialOpen={initialOpen}
      onOpenChange={setOpen}
    />
  )
}
