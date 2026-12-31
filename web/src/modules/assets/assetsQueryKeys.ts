/** Query keys of the assets module screens (T-1333 / C13, T-1334 / C14). Tenant-scoped; the tenant id is only part of
 *  the cache key, never sent in a request. Every key starts `['assets', tenantId, ...]`, so the card writes'
 *  `invalidateQueries(all)` reloads the register screens too. */
export const assetsQueryKeys = {
  all: (tenantId: string) => ['assets', tenantId] as const,
  list: (tenantId: string, type: string, scope: string) => ['assets', tenantId, type, scope] as const,
  documents: (tenantId: string, params: string) => ['assets', tenantId, 'documents', params] as const,
  documentsAll: (tenantId: string) => ['assets', tenantId, 'documents'] as const,
  document: (tenantId: string, id: string) => ['assets', tenantId, 'document', id] as const,
  balances: (tenantId: string, params: string) => ['assets', tenantId, 'balances', params] as const,
  balanceHistory: (tenantId: string, params: string) => ['assets', tenantId, 'balance-history', params] as const,
  movements: (tenantId: string, params: string) => ['assets', tenantId, 'movements', params] as const,
  cardLock: (tenantId: string, id: string) => ['assets', tenantId, 'card-lock', id] as const,
  settings: (tenantId: string) => ['assets', tenantId, 'settings'] as const,
  counts: (tenantId: string) => ['assets', tenantId, 'counts'] as const,
  countList: (tenantId: string, params: string) => ['assets', tenantId, 'counts', 'list', params] as const,
  count: (tenantId: string, id: string) => ['assets', tenantId, 'counts', 'detail', id] as const,
  countLines: (tenantId: string, id: string) => ['assets', tenantId, 'counts', 'lines', id] as const,
  countEntries: (tenantId: string, id: string) => ['assets', tenantId, 'counts', 'entries', id] as const,
  countResult: (tenantId: string, id: string) => ['assets', tenantId, 'counts', 'result', id] as const,
  optionsAll: (tenantId: string) => ['assets', tenantId, 'options'] as const,
  cardPhotos: (tenantId: string, cardId: string) => ['assets', tenantId, 'card-photos', cardId] as const,
  cardPhotoContent: (tenantId: string, cardId: string, photoId: string, kind: 'original' | 'thumbnail') =>
    ['assets', tenantId, 'card-photo-content', cardId, photoId, kind] as const,
  options: (tenantId: string, type: string, scope: string) => ['assets', tenantId, 'options', type, scope] as const,
}
