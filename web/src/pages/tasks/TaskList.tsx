/** TaskList — T-1380. The rows of the task inbox: the action in words, the document (number and kind), department and
 *  location as "code - title", who issued it, the age and a one-line summary of the lines. Never an id.
 *
 *  SR-13 (T-4481): the list is a column view of the shared table (`DataTable`). The columns the server can
 *  order by (created at, status, issuer, assignee, process code, instance id) carry the shared sort header,
 *  and the direction of the order is shown. The order itself is the server's (T-4480), so the table is in its
 *  controlled mode: it shows the order the server applied and asks for the next one. The table stacks into
 *  cards on a phone (`lf-table--stack`), so the narrow layout keeps the cards of the list. */
import { formatQuantity } from '@/lib/formatQuantity'
import type { Task } from '@/types/api'
import { StatusBadge } from '@/components/ui/StatusBadge'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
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
  /** SR-13 (T-4481): the order of the list (the server's) and the click on a column header. */
  sort: SortState
  onSort: (key: SortKey, direction: 'asc' | 'desc') => void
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

export function TaskList(p: TaskListProps) {
  const { m } = p

  /** The accessible name of the sort button of a column: the column and the direction it is in. A column
   *  that is not the sorted one keeps the name of its header (the order is announced by `aria-sort` on the
   *  header cell), so a name of its own never repeats a label of the screen (the status filter is one). */
  const sortName =
    (label: string) =>
    ({ direction }: { direction: 'asc' | 'desc' | 'none' }): string | undefined =>
      direction === 'none' ? undefined : `${label}: ${direction === 'asc' ? m.sortAsc : m.sortDesc}`

  const columns: DataTableColumn<Task>[] = [
    {
      id: 'task',
      header: m.colTask,
      stackLabel: m.colTask,
      render: (task) => {
        const kind = actionKind(task)
        return <div data-testid="task-name">{kind === 'other' ? task.node_name : m.actions[kind]}</div>
      },
    },
    {
      id: 'document',
      header: m.colDocument,
      stackLabel: m.colDocument,
      render: (task) => {
        const ctx = p.contextOf(task.instance_id)
        const doc = ctx?.doc ?? null
        const where = [p.label('org_unit', doc?.orgUnitId), p.label('location_node', doc?.locationId ?? doc?.fromLocationId ?? doc?.locationIds[0])]
          .filter((x) => x !== '')
          .join(' · ')
        const parties = doc && hasTwoSides(doc) ? fill2(m.fromTo, fromSide(doc, p.label), toSide(doc, p.label)) : ''
        const summary = linesSummary(ctx, m, p.label, p.locale)
        // SR-11: a process instance without a document is named by its process and reference, not "Unknown record".
        const named = ctx && !ctx.hasDocument ? [ctx.definitionName, task.correlation_key].filter((x): x is string => !!x).join(' - ') : ''
        const [number, ...subjectWords] = (named !== '' ? named : p.subjectOf(task.instance_id)).split(' - ')
        return (
          <>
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
          </>
        )
      },
    },
    {
      id: 'created_at',
      header: m.colCreated,
      stackLabel: m.colCreated,
      sortable: true,
      sortAriaLabel: sortName(m.colCreated),
      render: (task) => {
        const created = formatDateTimeInZone(task.created_at, { timeZone: TASKS_TIME_ZONE, locale: p.locale })
        // SR-13 (T-4481): the date and the time of the cell are two lines, so the column of the created at
        // stays narrow enough for the eight columns of the list to fit the list pane at 1440 px.
        const createdDate = formatDateInZone(task.created_at, { timeZone: TASKS_TIME_ZONE, locale: p.locale })
        const createdTime = formatTimeInZone(task.created_at, { timeZone: TASKS_TIME_ZONE, locale: p.locale })
        return (
          <>
            <div className="mono" data-testid="task-created-at">
              <span>{createdDate}</span>{' '}
              <span className="lf-tasklist__time">{createdTime}</span>
            </div>
            <div className="lf-muted" data-testid="task-age" title={created}>
              {ageText(task.created_at, p.now, p.locale)}
            </div>
          </>
        )
      },
    },
    {
      id: 'status',
      header: m.colStatus,
      stackLabel: m.colStatus,
      sortable: true,
      sortAriaLabel: sortName(m.colStatus),
      render: (task) => (
        <div data-testid="task-status">
          <StatusBadge status={task.status} domain="task" />
        </div>
      ),
    },
    {
      id: 'issuer',
      header: m.colIssuer,
      stackLabel: m.colIssuer,
      sortable: true,
      sortAriaLabel: sortName(m.colIssuer),
      render: (task) => {
        const ctx = p.contextOf(task.instance_id)
        // SR-13 (T-4481): the server names the issuer of the instance (T-4480); the document context
        // is the fallback for an instance the server could not name.
        const issuer =
          task.issuer_name ||
          (ctx?.issuerId ? (ctx.issuerLabel ?? (ctx.issuerId === p.userId ? p.refMsg.you : p.refMsg.anotherUser)) : '')
        return issuer !== '' ? <div className="lf-muted" data-testid="task-issuer">{m.issuedBy}: {issuer}</div> : null
      },
    },
    {
      id: 'assignee',
      header: m.colAssignee,
      stackLabel: m.colAssignee,
      sortable: true,
      sortAriaLabel: sortName(m.colAssignee),
      render: (task) =>
        task.assignee_ref ? (
          <div className="lf-muted">
            {p.refMsg.assignedTo}: <span data-testid="task-assignee">{p.assigneeText(task)}</span>
          </div>
        ) : null,
    },
    {
      id: 'process_code',
      header: m.definition,
      stackLabel: m.definition,
      sortable: true,
      sortAriaLabel: sortName(m.definition),
      // The process code the server sends is the NAME of the process (the definition name), so it
      // wraps at its spaces here — the name of a process is not a code that would break.
      render: (task) => (
        <div className="mono lf-tasklist__code" data-testid="task-process-code">
          {task.process_code ?? task.definition_name ?? ''}
        </div>
      ),
    },
    {
      id: 'instance_id',
      header: m.colInstance,
      stackLabel: m.colInstance,
      sortable: true,
      sortAriaLabel: sortName(m.colInstance),
      render: (task) => (
        <div className="mono" data-testid="task-bp-instance" data-instance-id={task.instance_id}>
          {shortInstanceId(task.instance_id)}
        </div>
      ),
    },
  ]

  return (
    <DataTable<Task>
      columns={columns}
      data={p.tasks}
      density="compact"
      emptyMessage={m.emptyTitle}
      selectedId={p.selectedId}
      getRowId={(task) => task.id}
      onRowClick={(task) => p.onSelect(task.id)}
      /* The order is the server's (T-4480): the table shows it and asks for the next one. */
      sort={{ columnId: p.sort.key, direction: p.sort.dir }}
      onSortChange={(columnId, direction) => p.onSort(columnId as SortKey, direction)}
      /* The table and the rows keep the names the unit and the e2e suites of this screen pin. */
      tableProps={{ className: 'lf-tasklist', 'data-testid': 'task-inbox-list' }}
      rowProps={(task) => ({ 'data-testid': 'task-row', 'data-task-id': task.id })}
    />
  )
}
