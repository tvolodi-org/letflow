/** T-3813 — query hooks of the Number sequences admin screen. */
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { numberSequencesApi, type NumberSequenceBody } from '@/api/numberSequences'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'

export function useNumberSequencesList() {
  const keys = useTenantScopedQueryKeys()
  return useQuery({ queryKey: keys.numberSequences.list(), queryFn: () => numberSequencesApi.list() })
}

export function useCreateNumberSequence() {
  const keys = useTenantScopedQueryKeys()
  const qc = useQueryClient()
  return useMutation({
    mutationFn: (body: NumberSequenceBody) => numberSequencesApi.create(body),
    onSettled: () => qc.invalidateQueries({ queryKey: keys.numberSequences.all() }),
  })
}
