/** hr.api — calls of the HR module routes (HR slice H1, build row W1; BP-HR-02). The Chief HR Officer list:
 *  a read of the stored list and a write that replaces it whole. No call sends a tenant identifier: the
 *  server reads the tenant from the session, so the list of one tenant can never reach another (INV-10). */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/hr'

/** The stored Chief HR Officer list: the user ids of the tenant that hold the HR permission. */
export interface HrOfficerList {
  officers: string[]
}

export const hrApi = {
  officers: () => client.get<HrOfficerList>(`${BASE}/officers`),
  /** Replaces the whole list; the server writes one audit line (who, when, the ids added and removed, the reason). */
  putOfficers: (officers: string[], reason: string) =>
    client.put<HrOfficerList>(`${BASE}/officers`, { officers, reason }),
}
