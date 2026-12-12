import { client } from './client'
import type { Task, CompleteTaskRequest, CursorPage, TaskStatus } from '@/types/api'

// Backend sends `task_id` but the frontend Task type uses `id`.
// Normalize at the API boundary so all callers can use task.id safely.
type RawTask = Omit<Task, 'id' | 'created_at' | 'updated_at'> & {
  task_id?: string
  id?: string
  created_at: string | number
  updated_at?: string | number
}

function normalizeTask(raw: RawTask): Task {
  const id = raw.id ?? raw.task_id ?? ''
  const created_at =
    typeof raw.created_at === 'number'
      ? new Date(raw.created_at / 1000).toISOString()
      : (raw.created_at as string)
  const updated_at =
    typeof raw.updated_at === 'number'
      ? new Date(raw.updated_at / 1000).toISOString()
      : raw.updated_at
  return { ...(raw as unknown as Task), id, created_at, updated_at }
}

function normalizeTaskPage(page: CursorPage<RawTask>): CursorPage<Task> {
  return { ...page, items: page.items.map(normalizeTask) }
}

/** SR-13 (T-4481): the narrowing and the order of the task list. The server owns them (T-4480):
 *  `filter` is the scope view (me / group / all), `sort` the column and `dir` its direction. */
export interface TaskListQuery {
  status?: TaskStatus
  instance_id?: string
  assignee_ref?: string
  filter?: 'me' | 'group' | 'all'
  sort?: string
  dir?: 'asc' | 'desc'
  cursor?: string
  page_size?: number
}

export const tasksApi = {
  list: (params?: TaskListQuery) =>
    client
      .get<CursorPage<RawTask>>('/api/v1/tasks', params as Record<string, unknown>)
      .then(normalizeTaskPage),

  get: (id: string) =>
    client.get<RawTask>(`/api/v1/tasks/${id}`).then(normalizeTask),

  complete: (id: string, body: CompleteTaskRequest) =>
    client.post<RawTask>(`/api/v1/tasks/${id}/complete`, body).then(normalizeTask),

  /** Self-service claim (policy TasksComplete). `assign` below is the administrator reassign route and needs TasksAssign. */
  claim: (id: string) =>
    client.post<RawTask>(`/api/v1/tasks/${id}/claim`, {}).then(normalizeTask),

  assign: (id: string) =>
    client.post<RawTask>(`/api/v1/tasks/${id}/assign`, {}).then(normalizeTask),

  reassign: (id: string, assigneeRef: string) =>
    client
      .post<RawTask>(`/api/v1/tasks/${id}/reassign`, { user_id: assigneeRef })
      .then(normalizeTask),

  /** Inbox: the tasks of the calling user, narrowed and ordered by the server (T-4480). */
  inbox: (params?: TaskListQuery) =>
    client
      .get<CursorPage<RawTask>>('/api/v1/tasks/inbox', params as Record<string, unknown>)
      .then(normalizeTaskPage),
}
