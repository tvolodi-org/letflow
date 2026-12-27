/** conclusionAttachments.api — BP-STOCK-59 / X4 slice X2 (design `docs/bp/stock/conclusions-x4-attachment.md`
 *  section 5, the API of slice X1). The files kept with a conclusion: the scan of the paper the authority gave
 *  and its annexes. No call sends a tenant identifier: the company comes from the sign-in, as in every other
 *  call of the register. */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/stock/conclusions'
const seg = (id: string) => encodeURIComponent(id)

/** One file of a conclusion. The name is the name of the uploaded file; the kind and the size are read from
 *  the stored bytes, never from what the caller declared. */
export interface ConclusionFile {
  id: string
  position: number
  is_main: boolean
  file_name: string | null
  content_type: string | null
  byte_size: number | null
  inserted_at: string
  uploaded_by: string | null
  uploaded_by_label: string | null
}

/** The list of the files and what the caller may do with them. The server decides (`can_write`), so a reader
 *  scoped to a department sees the list and no write. */
export interface ConclusionFiles {
  conclusion_id: string
  state: string
  attachments: ConclusionFile[]
  can_write: boolean
  limits: { max_files: number; max_bytes: number }
}

export const conclusionFilesApi = {
  list: (id: string) => client.get<ConclusionFiles>(`${BASE}/${seg(id)}/attachments`),
  /** Adds one file. The part is named `file`: the route reads no other part. */
  add: (id: string, file: File) => {
    const form = new FormData()
    form.append('file', file, file.name)
    return client.post<ConclusionFile>(`${BASE}/${seg(id)}/attachments`, form)
  },
  /** Replaces the file of one row: the old file goes and the new one comes (two audit lines are written). */
  replace: (id: string, attachmentId: string, file: File) => {
    const form = new FormData()
    form.append('file', file, file.name)
    return client.put<ConclusionFile>(`${BASE}/${seg(id)}/attachments/${seg(attachmentId)}`, form)
  },
  remove: (id: string, attachmentId: string) => client.delete<void>(`${BASE}/${seg(id)}/attachments/${seg(attachmentId)}`),
  /** The bytes of one file. They are binary, never JSON. */
  content: (id: string, attachmentId: string) =>
    client.getBlob(`${BASE}/${seg(id)}/attachments/${seg(attachmentId)}/content`),
}
