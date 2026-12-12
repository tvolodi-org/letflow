// @vitest-environment jsdom
/** T-4488: after a completion the open task panel shows the state AFTER the completion.
 *
 *  A read of the instance that is RUNNING when the completion lands answers with the state from before
 *  it, and the invalidation of that read JOINS the running read instead of starting a new one (the query
 *  holds no data yet, so there is nothing to cancel). The panel then keeps the form of the completed task
 *  with no submitted value -- the nightly browser run of 11 Dec 2026 failed on exactly that
 *  (`step U3b | verb expect_visible | expected text "uat-tmp-....letflow.qa.bizdala.com"`).
 *
 *  The fix reads the instance again once the running read has ended. The API is mocked. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import { renderHook, waitFor, cleanup, act } from '@testing-library/react'
import { QueryClient, QueryClientProvider, useQueries } from '@tanstack/react-query'
import type { ReactNode } from 'react'

vi.mock('@/auth/AuthContext', () => ({ useAuth: () => ({ session: { tenant_id: 'tid' } }) }))
vi.mock('@/api/tasks', () => ({ tasksApi: { complete: vi.fn() } }))

import { tasksApi } from '@/api/tasks'
import { useCompleteTask } from '@/hooks/useTasks'
import { referenceQueryKeys } from '@/lib/references/referenceQueryKeys'

const KEY = referenceQueryKeys.taskDocument('tid', 'i1')
const complete = vi.mocked(tasksApi.complete)

afterEach(() => {
  cleanup()
  vi.clearAllMocks()
})

describe('useCompleteTask: the open panel reads the instance again', () => {
  it('reads the instance again when its read was still running when the completion landed', async () => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })

    // The panel opened the task a moment ago: its read of the instance is RUNNING and answers with the
    // state from BEFORE the completion.
    let releaseFirst!: () => void
    const firstRead = new Promise<void>((resolve) => {
      releaseFirst = resolve
    })
    const read = vi.fn(async () => {
      if (read.mock.calls.length === 1) {
        await firstRead
        return 'BEFORE'
      }
      return 'AFTER'
    })
    complete.mockResolvedValue({ task_id: 't1', instance_id: 'i1', variables: { hostname: 'h' } } as never)

    const wrapper = ({ children }: { children: ReactNode }) => (
      <QueryClientProvider client={qc}>{children}</QueryClientProvider>
    )

    const { result } = renderHook(
      () => {
        const completeTask = useCompleteTask()
        // The observer of the panel: the query is active while it runs, so the invalidation of the
        // completion reaches it.
        const context = useQueries({ queries: [{ queryKey: KEY, queryFn: read, retry: false }] })
        return { completeTask, context }
      },
      { wrapper },
    )

    await waitFor(() => expect(read).toHaveBeenCalledTimes(1))

    act(() => {
      result.current.completeTask.mutate({ id: 't1', body: {} })
    })

    // Let the completion land while the read is STILL running: this is the race of the failed run (the
    // panel had opened the task a moment before the completion).
    await act(async () => {
      await new Promise((resolve) => setTimeout(resolve, 0))
    })

    // The running read ends with the state from before the completion.
    await act(async () => {
      releaseFirst()
      await firstRead
    })

    // The instance is read again: the panel gets the state after the completion.
    await waitFor(() => expect(read).toHaveBeenCalledTimes(2))
    await waitFor(() => expect(result.current.context[0]?.data).toBe('AFTER'))
  })

  it('reads the instance again when no read was running', async () => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    const read = vi.fn(async () => 'AFTER')
    complete.mockResolvedValue({ task_id: 't1', instance_id: 'i1', variables: { hostname: 'h' } } as never)

    const wrapper = ({ children }: { children: ReactNode }) => (
      <QueryClientProvider client={qc}>{children}</QueryClientProvider>
    )

    const { result } = renderHook(
      () => {
        const completeTask = useCompleteTask()
        const context = useQueries({ queries: [{ queryKey: KEY, queryFn: read, retry: false }] })
        return { completeTask, context }
      },
      { wrapper },
    )

    await waitFor(() => expect(read).toHaveBeenCalledTimes(1))

    await act(async () => {
      await result.current.completeTask.mutateAsync({ id: 't1', body: {} })
    })

    await waitFor(() => expect(read).toHaveBeenCalledTimes(2))
    expect(result.current.context[0]?.data).toBe('AFTER')
  })
})
