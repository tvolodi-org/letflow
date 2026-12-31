/** FilterBar — design-system component (NOTES.md §2, docs/frontend/design-system.md §7.7)
 *
 *  Layout only: it holds no filter *values*. Each control inside it is the
 *  composing page's own. Active filters are shown as removable chips
 *  (`activeChips` + `onRemoveChip`); the clear link shows only when a filter is
 *  active. `activeCount` is the older count-only form, kept for callers that
 *  have no chip labels.
 *
 *  `search` is the optional search of the list: it stands first in the bar
 *  (platform rule 20), the filters follow it.
 *
 *  T-5428 (platform rule 29c): on a phone the search stays visible and every other
 *  control stands behind one button "Filters (2)" — the number being the active
 *  filters. The button opens the shared dialog in full width with the same
 *  controls; they act at once, as on the desktop. "Show" closes the sheet and
 *  "Clear filters" clears. The chips of the active filters are not repeated on
 *  the page of a phone: the number of the button says it.
 */

import React, { useState } from 'react'
import { X } from 'lucide-react'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { Button } from './Button'
import { Dialog } from './Dialog'
import { filterBarMessages } from './filterBarMessages'
import { usePhoneLayout } from './layout/usePhoneLayout'

export interface FilterChip {
  id: string
  label: string
}

export interface FilterBarProps {
  children: React.ReactNode
  /** The optional search field of the list: rendered first in the bar (platform rule 20). */
  search?: React.ReactNode
  onClear?: () => void
  activeCount?: number
  activeChips?: FilterChip[]
  onRemoveChip?: (id: string) => void
  labels?: { clear?: string; remove?: string; filters?: string; show?: string }
  /** The test id of the bar (the default is `filter-bar`); a screen may name its own bar. */
  testId?: string
  /** A class of the bar itself (a screen that stands the bar in a place of its own names it). */
  className?: string
}

export function FilterBar(props: FilterBarProps): React.ReactElement {
  const { children, search, onClear, activeChips, onRemoveChip, activeCount } = props
  const locale = useUiLocale()
  const phone = usePhoneLayout()
  const [sheet, setSheet] = useState(false)

  const count = activeChips ? activeChips.length : (activeCount ?? 0)
  const showClear = !!onClear && count > 0
  const showEnd = count > 0
  const words = filterBarMessages[locale]
  // The words of the bar come from the catalogue of the language of the screen; a caller that has
  // its own word (the name of a module) gives it, the rest stays in the catalogue.
  const labels = {
    clear: props.labels?.clear ?? words.clear,
    remove: props.labels?.remove ?? words.remove,
  }
  const filtersWord = props.labels?.filters ?? words.filters
  const showWord = props.labels?.show ?? words.show

  const chips = activeChips ? (
    activeChips.map((chip) => (
      <span key={chip.id} className="lf-chip" data-testid="filter-bar-chip">
        {chip.label}
        <button
          type="button"
          aria-label={`${labels.remove}: ${chip.label}`}
          onClick={() => onRemoveChip?.(chip.id)}
        >
          <X className="lf-icon" aria-hidden="true" />
        </button>
      </span>
    ))
  ) : (
    <span className="lf-count" data-testid="filter-bar-count">
      {count}
    </span>
  )

  return (
    <>
      <div className={`lf-toolbar${phone ? ' lf-toolbar--phone' : ''}${props.className ? ` ${props.className}` : ''}`} data-testid={props.testId ?? 'filter-bar'}>
        {search !== undefined && search !== null && (
          <div className="lf-toolbar__search" data-testid="filter-bar-search">
            {search}
          </div>
        )}
        {phone ? (
          // Rule 29c: the search stays, the rest of the filters stands behind this button.
          <div className="lf-toolbar__phone">
            <Button variant="secondary" size="sm" onClick={() => setSheet(true)} data-testid="filter-bar-filters">
              {count > 0 ? `${filtersWord} (${count})` : filtersWord}
            </Button>
          </div>
        ) : (
          <>
            {children}
            {showEnd && (
              <div className="lf-toolbar__end">
                {chips}
                {showClear && (
                  <Button variant="ghost" size="sm" onClick={onClear} data-testid="filter-bar-clear">
                    {labels.clear}
                  </Button>
                )}
              </div>
            )}
          </>
        )}
      </div>
      {phone && sheet && (
        <Dialog
          open
          title={words.title}
          confirmText={showWord}
          onConfirm={() => setSheet(false)}
          onCancel={() => setSheet(false)}
          hideCancel
          testId="filter-bar-sheet"
        >
          <div className="lf-toolbar lf-toolbar--sheet" data-testid="filter-bar-sheet-filters">
            {children}
          </div>
          {showClear && (
            <Button variant="ghost" size="sm" onClick={onClear} data-testid="filter-bar-sheet-clear">
              {labels.clear}
            </Button>
          )}
        </Dialog>
      )}
    </>
  )
}
