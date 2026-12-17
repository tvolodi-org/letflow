/** The query keys of the exam module's screens. They live in the module's folder; the tenant id leads the key, as in
 *  every group of `@/api/queryKeys`. Screens take them bound to the active tenant from `useExamQueryKeys()`. */
import { useQueryKeyTenantId } from '@/api/useTenantScopedQueryKeys'

export const examQueryKeys = {
  all: (tenantId: string) => ['tenant', tenantId, 'exam'] as const,
  session: (tenantId: string, sessionId: string) => [...examQueryKeys.all(tenantId), 'session', sessionId] as const,
  /** ExamListPage's own list key (REQ-338) — deliberately not
   *  `queryKeys.entities.records(...)`: that group is REQ-336's own
   *  addition and REQ-338 does not depend on REQ-336 (see
   *  web/src/api/exam.ts's own moduledoc). */
  list: (tenantId: string, filters?: { page_size?: number }) =>
    [...examQueryKeys.all(tenantId), 'list', filters ?? {}] as const,
  /** ExamMyResultsPage's key (GH 3321): the caller's own finished sessions, per page. */
  mine: (tenantId: string, filters?: { cursor?: string | null; page_size?: number }) =>
    [...examQueryKeys.all(tenantId), 'mine', filters ?? {}] as const,
}

/** `examQueryKeys` with the active tenant applied. */
export function useExamQueryKeys() {
  const tenantId = useQueryKeyTenantId()
  return {
    all: () => examQueryKeys.all(tenantId),
    session: (sessionId: string) => examQueryKeys.session(tenantId, sessionId),
    list: (filters?: { page_size?: number }) => examQueryKeys.list(tenantId, filters),
    mine: (filters?: { cursor?: string | null; page_size?: number }) => examQueryKeys.mine(tenantId, filters),
  }
}
