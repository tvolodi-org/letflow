/** TaskList — T-1380. The rows of the task inbox: the action in words, the document (number and kind), org unit and
 *  location as "code - title", who issued it, the age and a one-line summary of the lines. Never an id.
 *
 *  SR-13 (T-4481): the list is a column view. The columns the server can order by (created at, status, issuer,
 *  assignee, process code, instance id) carry a sort button and the direction of the order is shown. The table
 *  stacks into cards on a phone (`lf-table--stack`), so the narrow layout keeps the cards of the list. */
import { ArrowDown, ArrowUp, ArrowUpDown } from 'lucide-react'
import { formatQuantity } from '@/lib/formatQuantity'
import type { Task } from '@/types/api'
import { StatusBadge } from '@/components/ui/StatusBadge'
import type { REFERENCE_MESSAGES } from '@/lib/references/referenceMessages'
import type { ReferenceType } from '@/lib/references/referenceLabel'
import { formatDateInZone, formatDateTimeInZone, formatTimeInZone } from '@/i18n/format'
import { TASKS_TIME_ZONE } from './taskTimeZone'
import { actionKind, ageText, fill, shortInstanceId, type SortKey, type SortState } from './taskInboxModel'
import { fromSide, hasTwoSides, toSide } from './taskParties'
import type { TaskContext } from './useTaskDocument'
import type { TaskMessages } from './taskMessages'

export interface TaskListProps {
  tasks: Task[]
  selectedId: string | null
  onSelect: (id: string) => void
  m: TaskMessages
  refMsg: (typeof REFERENCE_MESSAGES)['en']
  locale: string
  now: number
  userId: string | null
  subjectOf: (instanceId: string) => string
  contextOf: (instanceId: string) => TaskContext | null | undefined
  label: (type: ReferenceType, id: string | null | undefined) => string
  assigneeText: (t: Task) => string
  /** SR-13 (T-4481): the order of the list and the click on a column header. */
  sort: SortState
  onSort: (key: SortKey) => void
}

const fill2 = (t: string, from: string, to: string) => t.replace('{from}', from || '—').replace('{to}', to || '—')

/** "2 lines: first line" summary: item, quantity and unit of the first line, then how many more. */
function linesSummary(ctx: TaskContext | null | undefined, m: TaskMessages, label: TaskListProps['label'], locale: string): string {
  const lines = ctx?.doc?.lines ?? []
  if (lines.length === 0) return ''
  const first = lines[0]
  const head =
    first.assetId !== undefined
      ? `${label('assets_card', first.assetId)} × ${formatQuantity(first.quantity, locale)}`
      : `${label('catalog_item', first.catalog_item_id)} × ${formatQuantity(first.quantity, locale)} ${label('catalog_uom', first.catalog_uom_id)}`.trim()
  const count = lines.length === 1 ? m.linesOne : fill(m.linesMany, lines.length)
  return lines.length > 1 ? `${count}: ${head}, ${fill(m.moreLines, lines.length - 1)}` : `${count}: ${head}`
}

/** A column header the server can order by: the button carries the direction of the order (T-4481). */
function SortHead({
  column,
  label,
  sort,
  onSort,
  m,
}: {
  column: SortKey
  label: string
  sort: SortState
  onSort: (key: SortKey) => void
  m: TaskMessages
}) {
  const active = sort.key === column
  const Icon = active ? (sort.dir === 'asc' ? ArrowUp : ArrowDown) : ArrowUpDown
  return (
    <th
      scope="col"
      data-testid={`task-sort-${column}`}
      aria-sort={active ? (sort.dir === 'asc' ? 'ascending' : 'descending') : 'none'}
    >
      <button
        type="button"
        className="lf-sort"
        data-testid={`task-sort-button-${column}`}
        title={active ? `${label}: ${sort.dir === 'asc' ? m.sortAsc : m.sortDesc}` : undefined}
        onClick={() => onSort(column)}
      >
        {label}
        <span className="lf-sort__icon">
          <Icon className="lf-icon" aria-hidden="true" />
        </span>
      </button>
    </th>
  )
}

export function TaskList(p: TaskListProps) {
  const { m } = p
  return (
    <div className="lf-table-wrap">
      <table className="lf-table lf-table--compact lf-table--stack lf-tasklist" data-testid="task-inbox-list">
        <thead>
          <tr>
            <th scope="col">{m.colTask}</th>
            <th scope="col">{m.colDocument}</th>
            <SortHead column="created_at" label={m.colCreated} sort={p.sort} onSort={p.onSort} m={m} />
            <SortHead column="status" label={m.colStatus} sort={p.sort} onSort={p.onSort} m={m} />
            <SortHead column="issuer" label={m.colIssuer} sort={p.sort} onSort={p.onSort} m={m} />
            <SortHead column="assignee" label={m.colAssignee} sort={p.sort} onSort={p.onSort} m={m} />
            <SortHead column="process_code" label={m.definition} sort={p.sort} onSort={p.onSort} m={m} />
            <SortHead column="instance_id" label={m.colInstance} sort={p.sort} onSort={p.onSort} m={m} />
          </tr>
        </thead>
        <tbody>
          {p.tasks.map((task) => {
            const kind = actionKind(task)
            const ctx = p.contextOf(task.instance_id)
            const doc = ctx?.doc ?? null
            const where = [p.label('org_unit', doc?.orgUnitId), p.label('location_node', doc?.locationId ?? doc?.fromLocationId ?? doc?.locationIds[0])]
              .filter((x) => x !== '')
              .join(' · ')
            const parties = doc && hasTwoSides(doc) ? fill2(m.fromTo, fromSide(doc, p.label), toSide(doc, p.label)) : ''
            // SR-13 (T-4481): the server names the issuer of the instance (T-4480); the document context
            // is the fallback for an instance the server could not name.
            const issuer =
              task.issuer_name ||
              (ctx?.issuerId ? (ctx.issuerLabel ?? (ctx.issuerId === p.userId ? p.refMsg.you : p.refMsg.anotherUser)) : '')
            const selected = p.selectedId === task.id
            const summary = linesSummary(ctx, m, p.label, p.locale)
            // SR-11: a process instance without a document is named by its process and reference, not "Unknown record".
            const named = ctx && !ctx.hasDocument ? [ctx.definitionName, task.correlation_key].filter((x): x is string => !!x).join(' - ') : ''
            const [number, ...subjectWords] = (named !== '' ? named : p.subjectOf(task.instance_id)).split(' - ')
            const created = formatDateTimeInZone(task.created_at, { timeZone: TASKS_TIME_ZONE, locale: p.locale })
            // SR-13 (T-4481): the date and the time of the cell are two lines, so the column of the created at
            // stays narrow enough for the eight columns of the list to fit the list pane at 1440 px.
            const createdDate = formatDateInZone(task.created_at, { timeZone: TASKS_TIME_ZONE, locale: p.locale })
            const createdTime = formatTimeInZone(task.created_at, { timeZone: TASKS_TIME_ZONE, locale: p.locale })
            return (
              <tr
                key={task.id}
                data-testid="task-row"
                data-task-id={task.id}
                className={selected ? 'is-selected' : undefined}
                aria-current={selected ? 'true' : undefined}
                tabIndex={0}
                onClick={() => p.onSelect(task.id)}
                onKeyDown={(e) => {
                  if (e.key === 'Enter' || e.key === ' ') {
                    e.preventDefault()
                    p.onSelect(task.id)
                  }
                }}
              >
                <td className="is-primary" data-label={m.colTask}>
                  <div data-testid="task-name">{kind === 'other' ? task.node_name : m.actions[kind]}</div>
                </td>
                <td data-label={m.colDocument}>
                  <div data-testid="task-instance-id" data-instance-id={task.instance_id}>
                    {subjectWords.length > 0 ? <><code className="mono">{number}</code> - {subjectWords.join(' - ')}</> : number}
                  </div>
                  {where !== '' && <div className="lf-muted">{where}</div>}
                  {parties !== '' && <div className="lf-muted" data-testid="task-parties">{parties}</div>}
                  {summary !== '' && <div className="lf-muted" data-testid="task-lines-summary">{summary}</div>}
                  {doc?.eventTime && (
                    <div className="lf-muted" data-testid="task-doc-date">
                      {m.created}: {formatDateTimeInZone(doc.eventTime, { timeZone: TASKS_TIME_ZONE, locale: p.locale })}
                    </div>
                  )}
                </td>
                <td data-label={m.colCreated}>
                  <div className="mono" data-testid="task-created-at">
                    <span>{createdDate}</span>{' '}
                    <span className="lf-tasklist__time">{createdTime}</span>
                  </div>
                  <div className="lf-muted" data-testid="task-age" title={created}>
                    {ageText(task.created_at, p.now, p.locale)}
                  </div>
                </td>
                <td data-label={m.colStatus}>
                  <div data-testid="task-status">
                    <StatusBadge status={task.status} domain="task" />
                  </div>
                </td>
                <td data-label={m.colIssuer}>
                  {issuer !== '' && <div className="lf-muted" data-testid="task-issuer">{m.issuedBy}: {issuer}</div>}
                </td>
                <td data-label={m.colAssignee}>
                  {task.assignee_ref && (
                    <div className="lf-muted">
                      {p.refMsg.assignedTo}: <span data-testid="task-assignee">{p.assigneeText(task)}</span>
                    </div>
                  )}
                </td>
                <td data-label={m.definition}>
                  {/* The process code the server sends is the NAME of the process (the definition name), so it
                      wraps at its spaces here — the name of a process is not a code that would break. */}
                  <div className="mono lf-tasklist__code" data-testid="task-process-code">
                    {task.process_code ?? task.definition_name ?? ''}
                  </div>
                </td>
                <td data-label={m.colInstance}>
                  <div className="mono" data-testid="task-bp-instance" data-instance-id={task.instance_id}>
                    {shortInstanceId(task.instance_id)}
                  </div>
                </td>
              </tr>
            )
          })}
        </tbody>
      </table>
    </div>
  )
}
