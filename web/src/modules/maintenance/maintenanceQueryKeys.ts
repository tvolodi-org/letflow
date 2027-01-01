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
  /** M-6: the STORED link of a card (its class and its per-card exceptions). Its own key: the plan of the
   *  card and the link are two different answers of the server. */
  cardClass: (tenantId: string, cardId: string) => ['maintenance', tenantId, 'card-class', cardId] as const,
  /** The calendar of one range, `from..until` (the month view and the week view differ by the range), with
   *  the two filters of the screen (`type` and the class). */
  calendar: (tenantId: string, range: string, type: string, classId: string) =>
    ['maintenance', tenantId, 'calendar', range, type, classId] as const,
  /** The classes of the pick of the calendar (the active ones). Its own key: the list of the classes (M-6)
   *  reads the same rows with a paged shape, and one cache entry holds one shape. */
  calendarClasses: (tenantId: string) => ['maintenance', tenantId, 'calendar-classes'] as const,
  photos: (tenantId: string, id: string) => ['maintenance', tenantId, 'photos', id] as const,
  /** M-8: the meters of one equipment card (the list and the last reading of each). */
  meters: (tenantId: string, cardId: string) => ['maintenance', tenantId, 'meters', cardId] as const,
  /** M-6: the equipment classes; `active` is the filter of the list ('', 'true' or 'false'). */
  classes: (tenantId: string, active: string) => ['maintenance', tenantId, 'classes', active] as const,
  /** The one equipment card that a form reads by its id (the request form that opens with an equipment). */
  equipment: (tenantId: string, id: string) => ['maintenance', tenantId, 'equipment', id] as const,
  /** The people of the tenant, read by the search term (the picker of the person who does the work). */
  people: (tenantId: string, search: string) => ['maintenance', tenantId, 'people', search] as const,
  /** ONE person, read by its id (a person the list of the screen does not hold: retired, or past the page). */
  person: (tenantId: string, id: string) => ['maintenance', tenantId, 'person', id] as const,
  /** The prefix of every list of the classes: a change of the status of a plan invalidates the list whatever its
   *  filter is (the classes screen shows the status of the plan in every filter). */
  classesAll: (tenantId: string) => ['maintenance', tenantId, 'classes'] as const,
  class: (tenantId: string, id: string) => ['maintenance', tenantId, 'class', id] as const,
}
