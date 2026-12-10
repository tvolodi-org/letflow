/** BP-PLATFORM-39 part C — approval route API client (`Letflow.Routers.ApprovalRoutes`, permission
 *  ApprovalRoutesManage). GET lists one item per installed module; PUT replaces the whole route of one module. */
import { client } from './client'

export interface ApprovalRouteStage {
  who: { role: string } | { user_id: string }
  how_many: number
  one_action: boolean
  distinct_from_earlier: boolean
}

export interface ApprovalRoute {
  module_id: string
  installed: boolean
  /** Empty = no route (today's behaviour). */
  stages: ApprovalRouteStage[]
  changed_by: string | null
  changed_by_name: string | null
  changed_at: string | null
  reason: string | null
}

export interface ApprovalRoutesReply {
  items: ApprovalRoute[]
}

/** The body REPLACES the whole route: every stage with all four keys, plus the reason. */
export interface ApprovalRouteBody {
  stages: ApprovalRouteStage[]
  reason: string
}

export const approvalRoutesApi = {
  list: () => client.get<ApprovalRoutesReply>('/api/v1/approval-routes'),
  put: (moduleId: string, body: ApprovalRouteBody) =>
    client.put<ApprovalRoute>(`/api/v1/approval-routes/${encodeURIComponent(moduleId)}`, body),
}
