/** TanStack Query hooks for tasks */
import { useQuery, useMutation, useQueryClient, type QueryClient } from '@tanstack/react-query'
import { tasksApi, type TaskListQuery } from '@/api/tasks'
import type { CompleteTaskRequest, TaskStatus } from '@/types/api'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useAuth } from '@/auth/AuthContext'
import { referenceQueryKeys } from '@/lib/references/referenceQueryKeys'

export function useTasks(params?: { status?: TaskStatus; instance_id?: string }) {
  const taskKeys = useTenantScopedQueryKeys().tasks
  return useQuery({
    queryKey: taskKeys.list(params ?? {}),
    queryFn: () => tasksApi.list(params),
  })
}

export function useTask(id: string) {
  const taskKeys = useTenantScopedQueryKeys().tasks
  return useQuery({
    queryKey: taskKeys.detail(id),
    queryFn: () => tasksApi.get(id),
    enabled: !!id,
  })
}

/**
 * The task inbox of the calling user, narrowed and ordered by the server (T-4480, SR-13 / T-4481).
 *
 * `params` carries the narrowing (`filter`, `status`) and the order (`sort`, `dir`) the screen keeps in
 * its URL. They are part of the query key: another filter is another read, and the invalidation of
 * `tasks.inbox()` still reaches every variant of it.
 *
 * `poll` is off for a read that only feeds a counter: it refreshes on focus and after every task
 * action (the invalidation of `tasks.inbox()` reaches it), but it does not add a request to the poll
 * of the list itself.
 */
export function useTaskInbox(params?: TaskListQuery, options?: { poll?: boolean }) {
  const taskKeys = useTenantScopedQueryKeys().tasks
  const pollInterval = Number(import.meta.env.VITE_POLL_INTERVAL_MS ?? 10_000)
  const poll = options?.poll ?? true
  return useQuery({
    queryKey: taskKeys.inboxFiltered(params ?? {}),
    queryFn: () => tasksApi.inbox(params),
    refetchInterval: poll ? pollInterval : false,
    refetchIntervalInBackground: false,
  })
}

/**
 * The instance behind an open task panel, read again after a completion (T-4488).
 *
 * A read that is RUNNING when the completion lands answers with the state from BEFORE it, and the
 * invalidation of that read JOINS the running read instead of starting a new one: the query holds no
 * data yet, so there is nothing to cancel and the invalidation cannot replace the running read. The
 * open panel would then keep the state from before the completion -- the form of a completed task
 * shows no submitted value (the nightly browser run of 11 Dec 2026 failed on it). So: wait for the
 * running read to end and read the instance again, so the panel shows the state after the completion.
 *
 * Exported for the test of the hook (the behaviour is the point, not the wiring).
 */
export async function rereadTaskContext(qc: QueryClient, tenantId: string, instanceId: string): Promise<void> {
  const queryKey = referenceQueryKeys.taskDocument(tenantId, instanceId)
  const running = qc.getQueryCache().find({ queryKey })?.state.fetchStatus === 'fetching'
  await qc.invalidateQueries({ queryKey })
  if (running) await qc.refetchQueries({ queryKey })
}

export function useCompleteTask() {
  const qc = useQueryClient()
  const tenantId = useAuth().session?.tenant_id ?? ''
  const taskKeys = useTenantScopedQueryKeys().tasks
  return useMutation({
    mutationFn: ({ id, body }: { id: string; body: CompleteTaskRequest; onCompleted?: () => void }) =>
      tasksApi.complete(id, body),
    onSuccess: async (data, { id, onCompleted }) => {
      // T-4523: tell the caller first (its success toast), before the awaited re-read below: that read can queue
      // behind many other reads, and the toast must not wait for it.
      onCompleted?.()
      qc.invalidateQueries({ queryKey: taskKeys.detail(id) })
      qc.invalidateQueries({ queryKey: taskKeys.inbox() })
      // The completion changes the document the task is about (Issued -> Posted/Reversed): re-read it so an open panel shows the new state.
      if (data?.instance_id) await rereadTaskContext(qc, tenantId, data.instance_id)
    },
  })
}

export function useClaimTask() {
  const qc = useQueryClient()
  const taskKeys = useTenantScopedQueryKeys().tasks
  return useMutation({
    mutationFn: (id: string) => tasksApi.claim(id),
    onSuccess: (_data, id) => {
      qc.invalidateQueries({ queryKey: taskKeys.detail(id) })
      qc.invalidateQueries({ queryKey: taskKeys.inbox() })
    },
  })
}

export function useReassignTask() {
  const qc = useQueryClient()
  const taskKeys = useTenantScopedQueryKeys().tasks
  return useMutation({
    mutationFn: ({ id, assigneeRef }: { id: string; assigneeRef: string }) =>
      tasksApi.reassign(id, assigneeRef),
    onSuccess: (_data, { id }) => {
      qc.invalidateQueries({ queryKey: taskKeys.detail(id) })
    },
  })
}
