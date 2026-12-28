/** Query keys of the stock register screens (GH 3767 / REQ-724). The tenant id is only part of the cache key,
 *  never sent in a request. */
export const stockQueryKeys = {
  balances: (tenantId: string, params: string) => ['stock', tenantId, 'balances', params] as const,
  balanceHistory: (tenantId: string, params: string) => ['stock', tenantId, 'balance-history', params] as const,
  movements: (tenantId: string, params: string) => ['stock', tenantId, 'movements', params] as const,
  documents: (tenantId: string, params: string) => ['stock', tenantId, 'documents', params] as const,
  documentsAll: (tenantId: string) => ['stock', tenantId, 'documents'] as const,
  /** REQ-949: the receipts the picker of the inspection offers (the issued ones and the posted ones). The
   *  key sits under the documents, so a new document invalidates the list of the picker too. */
  inspectionReceipts: (tenantId: string) => ['stock', tenantId, 'documents', 'inspection-receipts'] as const,
  document: (tenantId: string, id: string) => ['stock', tenantId, 'document', id] as const,
  movementDocument: (tenantId: string, id: string) => ['stock', tenantId, 'movement-document', id] as const,
  names: (tenantId: string, type: string, ids: string) => ['stock', tenantId, 'names', type, ids] as const,
  options: (tenantId: string, type: string, scope: string) => ['stock', tenantId, 'options', type, scope] as const,
  quickCountTasks: (tenantId: string, instanceId: string) => ['stock', tenantId, 'quick-count-tasks', instanceId] as const,
  quickCountTask: (tenantId: string, taskId: string) => ['stock', tenantId, 'quick-count-task', taskId] as const,
  minimums: (tenantId: string, below: boolean) => ['stock', tenantId, 'minimums', below] as const,
  minimumsAll: (tenantId: string) => ['stock', tenantId, 'minimums'] as const,
  conclusions: (tenantId: string, params: string) => ['stock', tenantId, 'conclusions', params] as const,
  conclusion: (tenantId: string, id: string) => ['stock', tenantId, 'conclusion', id] as const,
  // BP-STOCK-59 / X4 slice X2: the files kept with a conclusion (the Documents tab).
  conclusionFiles: (tenantId: string, id: string) => ['stock', tenantId, 'conclusion-files', id] as const,
  workbookImports: (tenantId: string) => ['stock', tenantId, 'workbook-imports'] as const,
}
