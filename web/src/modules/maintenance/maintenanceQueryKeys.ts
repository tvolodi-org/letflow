/** Query keys of the maintenance module screens (GH 4802 / REQ-898). Tenant-scoped; the tenant id is only part of
 *  the cache key, never sent in a request. */
export const maintenanceQueryKeys = {
  all: (tenantId: string) => ['maintenance', tenantId] as const,
  list: (tenantId: string, status: string) => ['maintenance', tenantId, 'requests', status] as const,
  request: (tenantId: string, id: string) => ['maintenance', tenantId, 'request', id] as const,
  orders: (tenantId: string, status: string, card: string, type: string) =>
    ['maintenance', tenantId, 'orders', status, card, type] as const,
  /** The codes of the equipment classes, read by the list of the orders to name the class of an order. */
  classCodes: (tenantId: string) => ['maintenance', tenantId, 'class-codes'] as const,
  order: (tenantId: string, id: string) => ['maintenance', tenantId, 'order', id] as const,
  users: (tenantId: string) => ['maintenance', tenantId, 'users'] as const,
  myOrders: (tenantId: string) => ['maintenance', tenantId, 'my-orders'] as const,
  plan: (tenantId: string, cardId: string) => ['maintenance', tenantId, 'plan', cardId] as const,
  /** The calendar of one range, `from..until` (the month view and the week view differ by the range). */
  calendar: (tenantId: string, range: string) => ['maintenance', tenantId, 'calendar', range] as const,
  photos: (tenantId: string, id: string) => ['maintenance', tenantId, 'photos', id] as const,
  /** M-8: the meters of one equipment card (the list and the last reading of each). */
  meters: (tenantId: string, cardId: string) => ['maintenance', tenantId, 'meters', cardId] as const,
  /** M-6: the equipment classes; `active` is the filter of the list ('', 'true' or 'false'). */
  classes: (tenantId: string, active: string) => ['maintenance', tenantId, 'classes', active] as const,
  class: (tenantId: string, id: string) => ['maintenance', tenantId, 'class', id] as const,
}
