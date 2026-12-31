/** DataTable — design-system component (REQ-274, NOTES.md §2, README "Tables")
 *
 *  Sort state lives inside the component (asc/desc toggle) and is handed to
 *  `@tanstack/react-table` (headless: row/column/sort models only); all markup
 *  is ours and styled by `.lf-table*` from `components.css`.
 *
 *  Columns take either the original shape (`id`, `header`, `accessor`) or the
 *  design-system shape (`key`, `label`, `render`); both may be mixed, so existing
 *  callers keep working. A row's id comes from `getRowId`, else `row.id`.
 *  States: loading (skeleton rows), empty, load error with retry, per-row
 *  `error`/`retired` (`rowState`), selected (`selectedId`), compact density.
 *  Every cell has `data-label` so the table stacks into cards on phones. The sticky header is
 *  `.lf-table th` in components.css (an inline style on <thead> would keep it visible in the card layout).
 */

import React, { useMemo, useState } from 'react'
import {
  useReactTable,
  getCoreRowModel,
  getSortedRowModel,
  type ColumnDef,
  type SortingState,
} from '@tanstack/react-table'
import { ArrowDown, ArrowUp, ArrowUpDown, AlertTriangle } from 'lucide-react'
import { Button } from './Button'
import { EmptyState } from './EmptyState'
import { Skeleton } from './Skeleton'
import { deferClickState } from '@/utils/deferClickState'

export interface DataTableColumn<TRow> {
  id?: string
  key?: string
  header?: string
  label?: string
  accessor?: (row: TRow) => React.ReactNode
  render?: (row: TRow) => React.ReactNode
  sortable?: boolean
  sortValue?: (row: TRow) => string | number
  /**
   * The accessible name of the sort button of this column (SR-12, T-4478). The page owns the texts, so it
   * passes them in; the direction in the name is the one the click would apply. `undefined` leaves the
   * button without a name of its own (it keeps the text of the header) — the order of a column that is
   * not sorted is announced by `aria-sort` on the header cell.
   */
  sortAriaLabel?: (state: { direction: 'asc' | 'desc' | 'none' }) => string | undefined
  align?: 'start' | 'end'
  /** Mono type, never wrapped (codes, ids, dates). */
  mono?: boolean
  /** Label shown on the phone card; defaults to the header. */
  stackLabel?: string
  /** Phone card: no label row (the cell already says it, e.g. a StatusPill). */
  hideStackLabel?: boolean
  /**
   * The column of the actions of the row. The cell carries the class `is-actions` of the design system:
   * on a phone the card shows no "Actions" line (the actions speak for themselves), on a desk the column
   * stands at the right of the table.
   */
  actions?: boolean
}

export type DataTableRowState = 'error' | 'retired'

export interface DataTableProps<TRow> {
  columns: DataTableColumn<TRow>[]
  data: TRow[]
  isLoading?: boolean
  emptyMessage: string
  /** Optional second line and action for the empty state. */
  emptyText?: React.ReactNode
  emptyAction?: React.ReactNode
  onRowClick?: (row: TRow) => void
  selectedId?: string | null
  getRowId?: (row: TRow) => string
  rowState?: (row: TRow) => DataTableRowState | undefined
  density?: 'default' | 'compact'
  /** Load error message; shows a banner with a retry button instead of rows. */
  error?: React.ReactNode
  onRetry?: () => void
  skeletonRows?: number
  labels?: { loading: string; retry: string }
  /** Ref of the `<table>` (column resize attaches to it). */
  tableRef?: React.Ref<HTMLTableElement>
  /**
   * The sort the SERVER applied (SR-12, T-4478). With this prop the table does not sort the rows itself:
   * the rows keep the order the server sent, and a header click calls `onSortChange` instead of moving rows.
   * Without it the table keeps its own sort state (the rows are sorted in the browser).
   */
  sort?: { columnId: string | null; direction: 'asc' | 'desc' }
  /** The header of a sortable column was clicked; the direction is the one the click applies. */
  onSortChange?: (columnId: string, direction: 'asc' | 'desc') => void
  /**
   * The attributes of the `<table>` of a screen: its class and its test id (T-4481). The table keeps its
   * own classes; the class of the screen is added to them (the task list adds `lf-tasklist` for its
   * tighter cells). The test id replaces none: the table has none of its own.
   */
  tableProps?: { className?: string; 'data-testid'?: string }
  /**
   * The attributes of a row of a screen: the row test id and the id of the record the row shows
   * (T-4481 — the rows of the task list are pinned as `task-row` by the unit and the e2e suites). The
   * row test id replaces the one of the table (`datatable-row`) when the screen names one.
   */
  rowProps?: (row: TRow) => { 'data-testid'?: string; 'data-task-id'?: string }
}

interface Resolved<TRow> {
  id: string
  header: string
  cell: (row: TRow) => React.ReactNode
  col: DataTableColumn<TRow>
}

interface SortState {
  columnId: string | null
  direction: 'asc' | 'desc'
}

const DEFAULT_LABELS = { loading: 'Loading content', retry: 'Try again' }

function resolveColumns<TRow>(columns: DataTableColumn<TRow>[]): Resolved<TRow>[] {
  return columns.map((col, index) => ({
    id: col.id ?? col.key ?? String(index),
    header: col.header ?? col.label ?? '',
    cell: col.render ?? col.accessor ?? (() => null),
    col,
  }))
}

function cellClass<TRow>(col: DataTableColumn<TRow>): string | undefined {
  const parts = [
    col.align === 'end' ? 'is-end' : '',
    col.mono ? 'mono' : '',
    col.hideStackLabel ? 'is-check' : '',
    col.actions ? 'is-actions' : '',
  ].filter(Boolean)
  return parts.length > 0 ? parts.join(' ') : undefined
}

export function DataTable<TRow>(props: DataTableProps<TRow>): React.ReactElement {
  const {
    columns,
    data,
    isLoading = false,
    emptyMessage,
    onRowClick,
    selectedId = null,
    rowState,
    density = 'default',
    error,
    onRetry,
    skeletonRows = 5,
  } = props
  const labels = props.labels ?? DEFAULT_LABELS

  const [internalSort, setInternalSort] = useState<SortState>({ columnId: null, direction: 'asc' })
  // The server owns the order when the page passes `sort`: the table then shows that state and asks the
  // page to fetch the new order instead of moving the rows itself.
  const controlled = props.sort !== undefined
  const sortState: SortState = props.sort ?? internalSort

  const resolved = useMemo(() => resolveColumns(columns), [columns])

  const columnDefs = useMemo<ColumnDef<TRow>[]>(
    () =>
      resolved.map(({ id, header, cell, col }) => ({
        id,
        header,
        accessorFn: (row: TRow) => (col.sortValue ? col.sortValue(row) : cell(row)),
        enableSorting: !!col.sortable,
      })),
    [resolved],
  )

  // Stable between renders: a fresh array each render makes the sorted row model recompute, whose
  // change hook resets the page index and re-renders the table without end once `data` has changed.
  // In the controlled (server-sorted) mode the sorting state stays empty: the rows keep the order of
  // the server, and the browser never sorts them a second time.
  const sorting = useMemo<SortingState>(
    () =>
      controlled || !sortState.columnId
        ? []
        : [{ id: sortState.columnId, desc: sortState.direction === 'desc' }],
    [controlled, sortState.columnId, sortState.direction],
  )

  const table = useReactTable({
    data,
    columns: columnDefs,
    state: { sorting },
    getCoreRowModel: getCoreRowModel(),
    getSortedRowModel: getSortedRowModel(),
    // No pagination here. Without this, every render's fresh `sorting` array makes the sorted row model
    // report a change, tanstack queues a page-index reset, that sets state, and the table re-renders for ever
    // as soon as it has rows (a page froze after any reload of its rows).
    autoResetPageIndex: false,
  })

  // `table` is a stable ref (mutated in place), so memoizing on it would never
  // recompute after a sort change — read the (internally memoized) row model.
  const sortedRows = table.getSortedRowModel().rows

  function rowId(row: TRow): string | null {
    if (props.getRowId) return props.getRowId(row)
    const id = (row as { id?: unknown } | null)?.id
    return typeof id === 'string' || typeof id === 'number' ? String(id) : null
  }

  function handleHeaderClick(col: DataTableColumn<TRow>, id: string): void {
    if (!col.sortable) return
    // ISS-0662: deferred by one macrotask — see web/src/utils/deferClickState.ts.
    deferClickState(() => {
      if (controlled) {
        // The rule of the direction is one rule: a new column starts ascending, the same column flips.
        // The page owns the order, so it is told which direction the click applies.
        const nextDirection: 'asc' | 'desc' =
          sortState.columnId !== id
            ? 'asc'
            : sortState.direction === 'asc'
              ? 'desc'
              : 'asc'
        props.onSortChange?.(id, nextDirection)
        return
      }
      // The browser owns the order: the state is read from the state itself, so a second click in the
      // same task flips the direction as it did before the controlled mode existed.
      setInternalSort((prev) =>
        prev.columnId !== id
          ? { columnId: id, direction: 'asc' }
          : { columnId: id, direction: prev.direction === 'asc' ? 'desc' : 'asc' },
      )
    })
  }

  const hasError = error !== undefined && error !== null && error !== false
  const isEmpty = !isLoading && !hasError && data.length === 0
  const colSpan = Math.max(resolved.length, 1)

  return (
    <div className="lf-table-wrap" data-testid="data-table">
      <div data-testid="datatable-scroll-container">
        <table
          ref={props.tableRef}
          className={`lf-table lf-table--stack${density === 'compact' ? ' lf-table--compact' : ''}${props.tableProps?.className ? ` ${props.tableProps.className}` : ''}`}
          data-testid={props.tableProps?.['data-testid']}
        >
          <thead data-testid="datatable-header">
            <tr>
              {resolved.map(({ id, header, col }) => {
                const isActive = sortState.columnId === id
                const ariaSort = col.sortable
                  ? isActive
                    ? sortState.direction === 'asc'
                      ? 'ascending'
                      : 'descending'
                    : 'none'
                  : undefined
                const SortIcon = isActive ? (sortState.direction === 'asc' ? ArrowUp : ArrowDown) : ArrowUpDown
                const sortAriaLabel = col.sortAriaLabel?.({
                  direction: isActive ? sortState.direction : 'none',
                })
                return (
                  <th
                    key={id}
                    data-testid={`datatable-header-${id}`}
                    data-col={id}
                    aria-sort={ariaSort}
                    className={[col.align === 'end' ? 'is-end' : '', col.actions ? 'is-actions' : ''].filter(Boolean).join(' ') || undefined}
                    onClick={() => handleHeaderClick(col, id)}
                  >
                    {col.sortable ? (
                      <button type="button" className="lf-sort" aria-label={sortAriaLabel}>
                        {header}
                        <span data-testid={isActive ? `datatable-sort-indicator-${id}` : undefined} className="lf-sort__icon">
                          <SortIcon className="lf-icon" aria-hidden="true" />
                        </span>
                      </button>
                    ) : (
                      header
                    )}
                  </th>
                )
              })}
            </tr>
          </thead>
          <tbody data-testid="datatable-body" aria-busy={isLoading || undefined} aria-label={isLoading ? labels.loading : undefined}>
            {isLoading ? (
              Array.from({ length: skeletonRows }).map((_, rowIdx) => (
                <tr key={rowIdx} data-testid="datatable-skeleton-row">
                  {resolved.map(({ id, header, col }, colIdx) => (
                    <td key={id} data-label={col.stackLabel ?? header}>
                      <Skeleton width={`${60 + ((rowIdx + colIdx) % 3) * 15}%`} />
                    </td>
                  ))}
                </tr>
              ))
            ) : hasError ? (
              <tr>
                <td colSpan={colSpan} data-testid="datatable-error">
                  <div className="lf-banner lf-banner--danger" role="alert">
                    <AlertTriangle className="lf-icon" aria-hidden="true" />
                    <div>{error}</div>
                    {onRetry && (
                      <Button variant="secondary" size="sm" onClick={onRetry} data-testid="datatable-retry">
                        {labels.retry}
                      </Button>
                    )}
                  </div>
                </td>
              </tr>
            ) : isEmpty ? (
              <tr>
                <td colSpan={colSpan}>
                  <EmptyState
                    data-testid="datatable-empty-state"
                    title={emptyMessage}
                    text={props.emptyText}
                    action={props.emptyAction}
                  />
                </td>
              </tr>
            ) : (
              sortedRows.map((row) => {
                const rawRow = row.original
                const id = rowId(rawRow)
                const state = rowState?.(rawRow)
                const attrs = props.rowProps?.(rawRow)
                const classes = [
                  id !== null && id === selectedId ? 'is-selected' : '',
                  state === 'error' ? 'is-error' : '',
                  state === 'retired' ? 'is-retired' : '',
                ]
                  .filter(Boolean)
                  .join(' ')
                return (
                  <tr
                    key={row.id}
                    data-testid={attrs?.['data-testid'] ?? 'datatable-row'}
                    data-task-id={attrs?.['data-task-id']}
                    className={classes || undefined}
                    aria-current={id !== null && id === selectedId ? 'true' : undefined}
                    tabIndex={onRowClick ? 0 : undefined}
                    onClick={onRowClick ? () => onRowClick(rawRow) : undefined}
                    onKeyDown={
                      onRowClick
                        ? (event) => {
                            if (event.target !== event.currentTarget) return
                            if (event.key === 'Enter' || event.key === ' ') {
                              event.preventDefault()
                              onRowClick(rawRow)
                            }
                          }
                        : undefined
                    }
                  >
                    {resolved.map(({ id: colId, header, cell, col }, colIdx) => (
                      <td
                        key={colId}
                        data-testid={`datatable-cell-${colId}`}
                        data-label={col.stackLabel ?? header}
                        className={[cellClass(col), colIdx === 0 ? 'is-primary' : ''].filter(Boolean).join(' ') || undefined}
                      >
                        {cell(rawRow)}
                      </td>
                    ))}
                  </tr>
                )
              })
            )}
          </tbody>
        </table>
      </div>
    </div>
  )
}
