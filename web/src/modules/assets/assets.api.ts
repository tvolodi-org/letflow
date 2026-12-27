/** assets.api — T-1333 / C13. Calls of the assets module routes (REQ-750). Each write carries the idempotency key
 *  in the body and exactly the keys the route accepts; no call sends a tenant identifier. */
import { client } from '@/api/client'
import { entitiesApi } from '@/api/entities'
import { ORG_UNIT } from './assetsModel'
import type { CardPhoto, CardPhotoList } from './cardPhotosModel'
import type { EntityQueryFilterClause, EntityRecord } from '@/types/api'

const BASE = '/api/v1/modules/assets'

export const DELETED_FALSE: EntityQueryFilterClause = { field: 'deleted', op: 'eq', value: false }
export const ACTIVE_TRUE: EntityQueryFilterClause = { field: 'active', op: 'eq', value: true }

/** Body of a create or an update: strings only (decimals and dates stay strings); on update `null` removes an
 *  optional key. */
export type CardBody = Record<string, string | null>

const seg = (id: string) => encodeURIComponent(id)

const photosBase = (card: string) => `${BASE}/cards/${seg(card)}/photos`

export const assetsApi = {
  createCard: (b: CardBody, key: string) => client.post<EntityRecord>(`${BASE}/cards`, { ...b, idempotency_key: key }),
  updateCard: (id: string, b: CardBody, key: string) =>
    client.patch<EntityRecord>(`${BASE}/cards/${seg(id)}`, { ...b, idempotency_key: key }),
  /** T-1924: the official form ДА-2 of a card (.docx or PDF); no tenant identifier is sent. */
  printCardForm: (id: string, form: string, format: string, lang: string) =>
    client.getBlob(`${BASE}/cards/${seg(id)}/print`, { form, format, lang }),
  cardLock: (id: string) => client.get<{ posted: boolean; held?: boolean }>(`${BASE}/cards/${seg(id)}/lock`),
  retireCard: (id: string, key: string) =>
    client.post<EntityRecord>(`${BASE}/cards/${seg(id)}/retire`, { idempotency_key: key }),
  /** T-2042 (photos P3): the gallery of one card (routes of T-2041). No tenant identifier and no idempotency key:
   *  the server answers an upload of the same bytes again with 200 and the stored photo. */
  listCardPhotos: (card: string) => client.get<CardPhotoList>(photosBase(card)),
  uploadCardPhoto: (card: string, original: Blob, thumbnail: Blob, caption: string) => {
    const form = new FormData()
    form.append('original', original, 'photo.jpg')
    form.append('thumbnail', thumbnail, 'thumbnail.jpg')
    if (caption !== '') form.append('caption', caption)
    return client.post<CardPhoto>(photosBase(card), form)
  },
  cardPhotoContent: (card: string, photo: string, kind: 'original' | 'thumbnail') =>
    client.getBlob(`${photosBase(card)}/${seg(photo)}/${kind}`),
  setCardPhotoCaption: (card: string, photo: string, caption: string) =>
    client.patch<CardPhoto>(`${photosBase(card)}/${seg(photo)}`, { caption }),
  setCardPhotoMain: (card: string, photo: string) => client.post<CardPhoto>(`${photosBase(card)}/${seg(photo)}/main`, {}),
  orderCardPhotos: (card: string, photoIds: string[]) =>
    client.put<CardPhotoList>(`${photosBase(card)}/order`, { photo_ids: photoIds }),
  deleteCardPhoto: (card: string, photo: string) => client.delete<void>(`${photosBase(card)}/${seg(photo)}`),
}

/** The one "load everything" loop (cap and `truncated` flag included) is shared: lib/entities/fetchAllRecords. */
export { fetchAllRecords } from '@/lib/entities/fetchAllRecords'

/** Cards per request of the card list and of each "Load more" (T-1793). */
export const CARD_PAGE_SIZE = 100

export interface CardsPage {
  items: EntityRecord[]
  next_cursor: string | null
}

/** One page of cards in inventory-number order. */
export async function fetchCardsPage(
  type: string,
  filters: EntityQueryFilterClause[],
  cursor?: string,
  pageSize = CARD_PAGE_SIZE,
): Promise<CardsPage> {
  const res = await entitiesApi.queryRecords(type, {
    filters,
    sort: [{ field: 'inventory_number', dir: 'asc' }],
    page_size: pageSize,
    ...(cursor ? { cursor } : {}),
  })
  return { items: res.items, next_cursor: res.next_cursor ?? null }
}

/** The org units of the ids of one page of cards: one queryRecords with `record_id in ids` (the per-page read of
 *  the card list's org unit names, REQ-755 criterion 2). No active filter: a card of a retired unit still shows
 *  the unit's name. */
export async function fetchOrgUnits(ids: string[]): Promise<EntityRecord[]> {
  if (ids.length === 0) return []
  const res = await entitiesApi.queryRecords(ORG_UNIT, {
    filters: [{ field: 'record_id', op: 'in', value: ids }],
    page_size: ids.length,
  })
  return res.items
}

/** The server's `contains` is a SQL ilike without escaping: escape the wildcard characters so `%` and `_` search
 *  for themselves. */
const escapeLike = (q: string) => q.replace(/[\\%_]/g, '\\$&')

/** Server-side search: filters are AND-only, so number and name are two queries, merged by record_id and sorted by
 *  inventory number. `truncated` when either query has more pages than the first. */
export async function searchCards(
  type: string,
  filters: EntityQueryFilterClause[],
  q: string,
): Promise<{ items: EntityRecord[]; truncated: boolean }> {
  const value = escapeLike(q)
  const [byNumber, byName] = await Promise.all(
    ['inventory_number', 'name'].map((field) =>
      fetchCardsPage(type, [...filters, { field, op: 'contains', value }]),
    ),
  )
  const seen = new Map<string, EntityRecord>()
  for (const r of [...byNumber.items, ...byName.items]) if (!seen.has(r.record_id)) seen.set(r.record_id, r)
  const key = (r: EntityRecord) => String(r.field_values['inventory_number'] ?? '')
  const items = [...seen.values()].sort((a, b) => key(a).localeCompare(key(b)))
  return { items, truncated: byNumber.next_cursor !== null || byName.next_cursor !== null }
}
