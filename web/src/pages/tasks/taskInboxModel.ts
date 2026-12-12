/** taskInboxModel — T-1380 / GATE B R3. Pure functions of the task inbox: which tasks a user sees under each filter,
 *  the action a task asks for, counts and the age text. The client does not know the user's roles or groups, so a task
 *  that is open to a role, a group or nobody counts as "available"; the server decides who may claim it.
 *
 *  SR-13 (T-4481): the server owns the order and the narrowing. The client sends `status`, `sort`, `dir` and
 *  `filter` and shows what comes back — the model here only reads that state out of the URL. */
import type { Task } from '@/types/api'

export type FilterType = 'me' | 'group' | 'all'
export type TaskClass = 'mine' | 'available' | 'other'
export type ActionKind = 'post' | 'approve' | 'reverse' | 'other'

/** The columns of the task list the tasks API can order by (T-4480). */
export type SortKey = 'created_at' | 'status' | 'issuer' | 'assignee' | 'process_code' | 'instance_id'
export type SortDir = 'asc' | 'desc'

export const SORT_KEYS: readonly SortKey[] = [
  'created_at',
  'status',
  'issuer',
  'assignee',
  'process_code',
  'instance_id',
]

/** The task statuses the API accepts as a filter (T-4480). */
export const STATUS_FILTER_VALUES = ['PENDING', 'COMPLETED', 'CANCELLED'] as const
export type StatusFilterValue = (typeof STATUS_FILTER_VALUES)[number]

export interface SortState {
  /** The ordered column; null = the server default (newest first). */
  key: SortKey | null
  dir: SortDir
}

/** Reads the sort state out of the URL. An unknown value falls back to the server default. */
export function parseSort(rawSort: string | null, rawDir: string | null): SortState {
  if (!rawSort) return { key: null, dir: 'asc' }
  const desc = rawDir === 'desc' || (rawDir !== 'asc' && rawSort.startsWith('-'))
  const name = rawSort.startsWith('-') ? rawSort.slice(1) : rawSort
  // 'created' / '-created' is the order the client-side sort of T-1380 wrote into the URL.
  if (name === 'created') return { key: 'created_at', dir: desc ? 'desc' : 'asc' }
  if (!SORT_KEYS.includes(name as SortKey)) return { key: null, dir: 'asc' }
  return { key: name as SortKey, dir: desc ? 'desc' : 'asc' }
}

/** What a click on a column header does: a new column starts ascending, the same column flips. */
export function toggleSort(state: SortState, key: SortKey): SortState {
  if (state.key === key) return { key, dir: state.dir === 'asc' ? 'desc' : 'asc' }
  return { key, dir: 'asc' }
}

/** The query parameters for the API. Absent = the server default (newest first). */
export function sortParams(state: SortState): { sort?: SortKey; dir?: SortDir } {
  if (!state.key) return {}
  return { sort: state.key, dir: state.dir }
}

/** Reads the status filter out of the URL. An unknown value means "every status". */
export function parseStatusFilter(raw: string | null): StatusFilterValue | '' {
  return STATUS_FILTER_VALUES.includes(raw as StatusFilterValue) ? (raw as StatusFilterValue) : ''
}

/**
 * The instance column of the task list shows the SHORT id of the instance: the platform never shows a raw
 * uuid in a list (T-1378 — "a reference field never shows an id"; four tests of this screen hold it). The
 * full id stays in the `data-instance-id` attribute of the cell. The eight characters are the cut the
 * product uses for an id in a list (the instance board and the DLQ read the same way).
 */
export function shortInstanceId(instanceId: string | undefined): string {
  if (!instanceId) return ''
  return instanceId.slice(0, 8) || instanceId
}

type Addressed = Pick<Task, 'status' | 'assignee_ref' | 'assignee_type' | 'is_starter'>

export function classify(task: Addressed, userId: string | null): TaskClass {
  const type = (task.assignee_type ?? '').toUpperCase()
  // T-3296: the starter completes their STARTER task directly; a holder of its role claims it first, like a role task.
  if ((userId !== null && task.assignee_ref === userId) || (type === 'STARTER' && task.is_starter === true)) return 'mine'
  if (task.status !== 'PENDING') return 'other'
  if (!task.assignee_ref || type === '' || type === 'ROLE' || type === 'GROUP' || type === 'STARTER') return 'available'
  return 'other'
}

/** What the filter shows. `all` is the caller's (it needs TasksAssign); the filter itself never narrows it. */
export function matchesFilter(task: Addressed, filter: FilterType, userId: string | null): boolean {
  if (filter === 'all') return true
  const c = classify(task, userId)
  if (filter === 'group') return c === 'available'
  return c === 'mine' || c === 'available'
}

export function counts(tasks: Addressed[], userId: string | null): Record<FilterType, number> {
  return {
    me: tasks.filter((t) => matchesFilter(t, 'me', userId)).length,
    group: tasks.filter((t) => matchesFilter(t, 'group', userId)).length,
    all: tasks.length,
  }
}

/** The action a task stands for, from its node (`post`, `approve`, `reverse` in the stock flows). */
export function actionKind(task: Pick<Task, 'node_id' | 'node_name'>): ActionKind {
  const text = `${task.node_name} ${task.node_id}`.toLowerCase()
  if (text.includes('approv')) return 'approve'
  if (text.includes('revers')) return 'reverse'
  if (/\bpost/.test(text)) return 'post'
  return 'other'
}

const UNITS: [Intl.RelativeTimeFormatUnit, number][] = [
  ['day', 86_400_000],
  ['hour', 3_600_000],
  ['minute', 60_000],
]

/** "3 minutes ago" in the UI language; "now" under a minute. */
export function ageText(iso: string | undefined, now: number, locale: string): string {
  if (!iso) return ''
  const t = new Date(iso).getTime()
  if (Number.isNaN(t)) return ''
  const diff = Math.max(0, now - t)
  const fmt = new Intl.RelativeTimeFormat(locale, { numeric: 'auto' })
  for (const [unit, ms] of UNITS) {
    if (diff >= ms) return fmt.format(-Math.floor(diff / ms), unit)
  }
  return fmt.format(0, 'minute')
}

export function fill(template: string, n: number): string {
  return template.replace('{n}', String(n))
}
