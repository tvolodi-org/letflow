/** inspection.api — T-3454 (owner D-222 option B). The call of the stock inspection route. The inspection is saved
 *  and issued by one call (`POST /inspections`), so there is no draft, no issue call and no idempotency key here.
 *  The receipt the inspection names is read with the ordinary document route. */
import { client } from '@/api/client'
import { documentsApi, type DocumentRow, type StockDocument } from '../documents/documents.api'

const BASE = '/api/v1/modules/stock/inspections'
/** The largest `limit` the document list accepts (`@max_limit` of `Documents`); a bigger one is `invalid_filter`. */
const MAX_LIMIT = '100'

/** The body of `POST /inspections`: the receipt, an optional note and the damaged quantity per receipt line. */
export type InspectionBody = Record<string, unknown>

export interface InspectionPageBody {
  next_cursor: string | null
  rows: DocumentRow[]
}

export const inspectionsApi = {
  /** Saves and issues the inspection of one receipt in one call. */
  create: (body: InspectionBody) => client.post<StockDocument>(BASE, body),
  /** The receipts the picker offers: the issued ones and the posted ones (the server accepts both for an
   *  inspection). The list filter `issued` leaves the posted receipts out (`Documents.filter_state/2` drops the
   *  posted mark from it), so the two states are asked for separately. */
  issuedReceipts: async (): Promise<InspectionPageBody> => {
    const [issued, posted] = await Promise.all([
      documentsApi.list({ kind: 'receipt', state: 'issued', limit: MAX_LIMIT }),
      documentsApi.list({ kind: 'receipt', state: 'posted', limit: MAX_LIMIT }),
    ])
    return { next_cursor: null, rows: [...issued.rows, ...posted.rows] }
  },
}
