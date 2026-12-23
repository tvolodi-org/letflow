/** PaginationControls — design-system component (REQ-287, docs/frontend/design-system.md §7.8)
 *
 *  Pure derived-value component — it holds no state of its own. Supports
 *  known-total pagination ("Showing X-Y of Z") and cursor pagination where
 *  `totalItems` is `null` and the caller supplies `hasNextPage` instead
 *  (neither AuditLogPage nor InstanceBoardPage can provide a total row count).
 *  Markup is the table footer + pager of the design system (`.lf-table-foot`,
 *  `.lf-pager`); Previous/Next stay real labelled buttons.
 *
 *  The words come from the shared UI glossary (T-5105, docs/glossary-ui.md): the pager speaks
 *  the language of the screen. A caller that passes `labels` keeps its own words.
 *
 *  An empty list has no pager: "Showing 1-25" of nothing is a lie. A known total says so
 *  itself; a cursor list says it with `itemCount` (the rows of this page).
 */

import React from 'react'
import { Button } from './Button'
import { useGlossary } from '@/i18n/glossary'

export interface PaginationControlsProps {
  page: number // 1-indexed current page
  pageSize: number // one of 25, 50, 100
  totalItems: number | null // null when total is unknown (cursor-based pagination)
  onPageChange: (page: number) => void
  onPageSizeChange?: (pageSize: number) => void // omit to hide the size selector
  hasNextPage?: boolean // consulted only when totalItems is null
  /** The rows of this page — the cursor case, where the caller knows the rows and not the total. */
  itemCount?: number
  labels?: { showing: string; of: string; previous: string; next: string; page: string; itemsPerPage: string; pages: string }
}

export const PAGE_SIZE_OPTIONS = [25, 50, 100] as const

export function PaginationControls(props: PaginationControlsProps): React.ReactElement | null {
  const { page, pageSize, totalItems, onPageChange, onPageSizeChange, hasNextPage, itemCount } = props
  const glossary = useGlossary()
  const labels = props.labels ?? {
    showing: glossary['pager.showing'],
    of: glossary['pager.of'],
    previous: glossary['pager.previous'],
    next: glossary['pager.next'],
    page: glossary['pager.page'],
    itemsPerPage: glossary['pager.itemsPerPage'],
    pages: glossary['pager.pages'],
  }

  // An empty list has no pager. A known total says it itself; a cursor list says it with the
  // row count of the page (without it the old behaviour stands: the caller may not know).
  const isEmpty = totalItems === 0 || (totalItems === null && page === 1 && itemCount === 0)
  if (isEmpty) return null

  const start = (page - 1) * pageSize + 1
  const end = totalItems === null ? page * pageSize : Math.min(page * pageSize, totalItems)

  const isPrevDisabled = page <= 1
  const isNextDisabled = totalItems === null ? hasNextPage !== true : page * pageSize >= totalItems
  const showSizeSelector = onPageSizeChange !== undefined

  return (
    <div className="lf-table-foot" data-testid="pagination-controls">
      <span data-testid="pagination-summary">
        {labels.showing}{' '}
        <span className="mono">
          {start}-{end}
        </span>
        {totalItems !== null && (
          <>
            {' '}
            {labels.of} <span className="mono">{totalItems}</span>
          </>
        )}
      </span>
      <nav className="lf-pager" aria-label={labels.pages}>
        {showSizeSelector && (
          <span className="lf-control">
            <select
              data-testid="pagination-size-select"
              aria-label={labels.itemsPerPage}
              value={pageSize}
              onChange={(event) => onPageSizeChange?.(Number(event.target.value))}
            >
              {PAGE_SIZE_OPTIONS.map((size) => (
                <option key={size} value={size}>
                  {size} / {labels.page}
                </option>
              ))}
            </select>
          </span>
        )}
        <span data-testid="pagination-prev">
          <Button variant="secondary" size="sm" disabled={isPrevDisabled} onClick={() => onPageChange(page - 1)}>
            {labels.previous}
          </Button>
        </span>
        <span data-testid="pagination-next">
          <Button variant="secondary" size="sm" disabled={isNextDisabled} onClick={() => onPageChange(page + 1)}>
            {labels.next}
          </Button>
        </span>
      </nav>
    </div>
  )
}
