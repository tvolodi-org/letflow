/** T-3300 (START-3) — start a process by name and say where its first screen is. `POST /instances` with empty variables
 *  and NO idempotency key (D-219: every click is one new instance), then the pending task of the new instance that the
 *  caller may complete or claim. Without such a task (or when it cannot be read) the instance page is the screen: the
 *  instance exists, so the start is never repeated. A caller who left the page is not pulled back. */
import { useCallback, useEffect, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useQueryClient } from '@tanstack/react-query'
import { instancesApi } from '@/api/instances'
import { tasksApi } from '@/api/tasks'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { P, useAccess } from '@/auth/access'
import { classify } from '@/pages/tasks/taskInboxModel'

export function useStartProcess() {
  const navigate = useNavigate()
  const qc = useQueryClient()
  const keys = useTenantScopedQueryKeys()
  const access = useAccess()
  const mayReadTasks = access.can(P.TasksRead)
  const userId = access.userId
  const [pending, setPending] = useState(false)
  const [error, setError] = useState<unknown>(null)
  // A ref, not the state: two clicks (or a doubled effect) in one frame must send one start.
  const inFlight = useRef(false)
  const mounted = useRef(true)
  useEffect(() => {
    mounted.current = true
    return () => {
      mounted.current = false
    }
  }, [])

  const firstTaskId = useCallback(
    async (instanceId: string): Promise<string | null> => {
      if (!mayReadTasks) return null
      try {
        const page = await tasksApi.list({ instance_id: instanceId, status: 'PENDING' })
        const open = page.items.filter((t) => t.instance_id === instanceId)
        const task = open.find((t) => classify(t, userId) === 'mine') ?? open.find((t) => classify(t, userId) === 'available')
        return task?.id || null
      } catch {
        return null
      }
    },
    [mayReadTasks, userId],
  )

  const start = useCallback(
    async (definitionName: string, opts?: { replace?: boolean }) => {
      if (inFlight.current) return
      inFlight.current = true
      setPending(true)
      setError(null)
      try {
        const created = await instancesApi.start({ definition_name: definitionName, initial_variables: {} })
        const taskId = await firstTaskId(created.instance_id)
        void qc.invalidateQueries({ queryKey: keys.instances.all() })
        void qc.invalidateQueries({ queryKey: keys.tasks.all() })
        if (!mounted.current) return
        const to = taskId ? `/tasks?task=${encodeURIComponent(taskId)}` : `/instances/${created.instance_id}`
        navigate(to, { replace: opts?.replace === true })
      } catch (err) {
        if (mounted.current) setError(err ?? new Error('start failed'))
      } finally {
        inFlight.current = false
        if (mounted.current) setPending(false)
      }
    },
    [firstTaskId, keys, navigate, qc],
  )

  return { start, pending, error }
}
