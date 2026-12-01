/** inspection.api — T-3454 (owner D-222 option B). The call of the stock inspection route. The inspection is saved
 *  and issued by one call (`POST /inspections`), so there is no draft, no issue call and no idempotency key here.
 *  The receipt the inspection names is read with the ordinary document route. */
import { client } from '@/api/client'
import { documentsApi, type DocumentRow, type StockDocument } from '../documents/documents.api'

const BASE = '/api/v1/modules/stock/inspections'

/** The body of `POST /inspections`: the receipt, an optional note and the damaged quantity per receipt line. */
export type InspectionBody = Record<string, unknown>

export interface InspectionPageBody {
  next_cursor: string | null
  rows: DocumentRow[]
}

export const inspectionsApi = {
  /** Saves and issues the inspection of one receipt in one call. */
  create: (body: InspectionBody) => client.post<StockDocument>(BASE, body),
  /** The issued receipts the picker offers (the inspection names an issued receipt). */
  issuedReceipts: () =>
    documentsApi.list({ kind: 'receipt', state: 'issued', limit: '200' }) as Promise<InspectionPageBody>,
}
