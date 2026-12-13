/** hr.api — calls of the HR module routes (HR slice H1, build row W1; BP-HR-02). The Chief HR Officer list:
 *  a read of the stored list and a write that replaces it whole. No call sends a tenant identifier: the
 *  server reads the tenant from the session, so the list of one tenant can never reach another (INV-10). */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/hr'

/** The stored Chief HR Officer list: the user ids of the tenant that hold the HR permission. */
export interface HrOfficerList {
  officers: string[]
}

/** One signer period of one company (BP-HR-04). An empty `valid_to` means the period is open. */
export interface HrSignerPeriod {
  record_id: string
  legal_entity_id: string
  name: string
  title: string
  valid_from: string
  valid_to: string | null
}

export interface HrSignerList {
  items: HrSignerPeriod[]
}

/** The body of a new signer: the company, the name, the title and the date the period starts. */
export interface HrSignerBody {
  legal_entity_id: string
  name: string
  title: string
  valid_from: string
}

export const hrApi = {
  officers: () => client.get<HrOfficerList>(`${BASE}/officers`),
  /** Replaces the whole list; the server writes one audit line (who, when, the ids added and removed, the reason). */
  putOfficers: (officers: string[], reason: string) =>
    client.put<HrOfficerList>(`${BASE}/officers`, { officers, reason }),
  /** The signer periods of the tenant. The screen shows the periods of the company it has chosen, so
   *  one read of the tenant's periods serves every company (the query key then carries every input
   *  that changes the answer: the tenant, and nothing else). */
  signers: () => client.get<HrSignerList>(`${BASE}/signers`),
  /** Names a signer of a company from a date; the server closes the open period the day before. */
  createSigner: (body: HrSignerBody) => client.post<HrSignerPeriod>(`${BASE}/signers`, body),
}
