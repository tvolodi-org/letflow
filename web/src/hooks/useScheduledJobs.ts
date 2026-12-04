/** BP-DESIGNER-20 — query hooks of the Scheduled jobs screen. */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { scheduledJobsApi, type ScheduledJobCreate, type ScheduledJobEdit } from '@/api/scheduledJobs'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'

export function useScheduledJobsList() {
  const keys = useTenantScopedQueryKeys()
  // A 404 means the platform flag is off: not worth retrying.
  return useQuery({ queryKey: keys.scheduledJobs.list(), queryFn: () => scheduledJobsApi.list(), retry: false })
}

export function useScheduledJobMutations() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  const settle = () => qc.invalidateQueries({ queryKey: keys.scheduledJobs.all() })
  return {
    create: useMutation({ mutationFn: (b: ScheduledJobCreate) => scheduledJobsApi.create(b), onSettled: settle }),
    update: useMutation({
      mutationFn: (v: { id: string; body: ScheduledJobEdit }) => scheduledJobsApi.update(v.id, v.body),
      onSettled: settle,
    }),
    setEnabled: useMutation({
      mutationFn: (v: { id: string; enabled: boolean }) => scheduledJobsApi.setEnabled(v.id, v.enabled),
      onSettled: settle,
    }),
  }
}
