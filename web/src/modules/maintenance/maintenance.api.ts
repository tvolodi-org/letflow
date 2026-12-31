/** maintenance.api — GH 4802 / REQ-898. Calls of the maintenance routes (REQ-894 / REQ-895 / REQ-896). Every write
 *  carries the idempotency key in the body and exactly the keys the route accepts; no call sends a tenant
 *  identifier (the tenant comes from the token). */
import { client } from '@/api/client'

const BASE = '/api/v1/modules/maintenance'

const seg = (id: string) => encodeURIComponent(id)

export const URGENCIES = ['low', 'normal', 'urgent'] as const
export type Urgency = (typeof URGENCIES)[number]

export const REQUEST_STATUSES = ['new', 'ordered', 'rejected'] as const
export type RequestStatus = (typeof REQUEST_STATUSES)[number]

/** The equipment of a request: the two readable fields of the asset card, never its id alone. */
export interface RequestAsset {
  id: string
  inventory_number: string | null
  name: string | null
}

export interface RequestOrderRef {
  id: string
  number: string | null
}

/** One work request as the server shows it (`Letflow.Modules.Maintenance.Requests`). */
export interface MaintenanceRequest {
  id: string
  number: string | null
  status: RequestStatus
  asset: RequestAsset
  description: string
  urgency: Urgency
  reported_by: string
  reject_reason: string | null
  order: RequestOrderRef | null
  photo_count: number
  created_at: string
}

/** One photo of a request (`Letflow.Modules.Maintenance.Photos`). */
export interface MaintenancePhoto {
  id: string
  position: number
  caption: string | null
  has_thumbnail: boolean
  inserted_at: string
}

export interface RequestListPage {
  rows: MaintenanceRequest[]
  next_cursor: string | null
}

export interface CreateRequestBody {
  asset_card_id: string
  description: string
  urgency: Urgency
}

export const ORDER_STATUSES = ['open', 'in_work', 'done', 'closed', 'cancelled'] as const
export type OrderStatus = (typeof ORDER_STATUSES)[number]

/** The kind of the work of an order (M-6): a repair after a fault, or the planned repair of a plan. */
export const ORDER_TYPES = ['corrective', 'preventive'] as const
export type OrderType = (typeof ORDER_TYPES)[number]

/** One work order as the server shows it (`Letflow.Modules.Maintenance.Orders`). `status` may also be `unknown`. */
export interface MaintenanceOrder {
  id: string
  number: string | null
  status: string
  assignee_user_id: string | null
  asset: RequestAsset
  request: RequestOrderRef | null
  description: string
  urgency: Urgency
  work_done: string | null
  done_by: string | null
  done_at: string | null
  closed_by: string | null
  closed_at: string | null
  created_at: string
  /** M-6 / M-10: the planned date (ISO) of a planned order, else null. */
  planned_date?: string | null
  type?: string
  /** M-6: the record id of the equipment class whose plan made this order, else null. */
  plan_id?: string | null
}

export interface OrderListPage {
  rows: MaintenanceOrder[]
  next_cursor: string | null
}

export interface CreateOrderBody {
  request_id?: string
  asset_card_id?: string
  description?: string
  urgency?: Urgency
  assignee_user_id?: string
}

/** One next due date of a card plan (`GET /cards/:id/plan`, `Combine.due`). */
export interface PlanDueEntry {
  date: string
  work_key: string
  includes: string[]
}

export interface PlanWork {
  key: string
  name?: string | null
  /** The period of the work in the plan: the period of the class, or the own period of the card. The server
   *  always sends both (`Combine.effective_works/2` merges them into the works of the plan). */
  period_value: number
  period_unit: 'day' | 'month'
}

export interface CardPlan {
  card_id: string
  class: { id: string; code: string | null; name: string | null } | null
  combine_mode: string
  works: PlanWork[]
  due: PlanDueEntry[]
}

/** M-10: one plan date with no order yet (`GET /plans/due`). */
export interface DueRow {
  date: string
  overdue: boolean
  asset: RequestAsset
  class: { id: string; code: string | null; name: string | null }
  work_key: string
  work_name: string | null
  includes: { key: string; name: string | null }[]
}

export interface DueView {
  today: string | null
  truncated: boolean
  rows: DueRow[]
}

/** One work type of an equipment class (M-6): the work itself and the period it repeats in. */
export interface WorkType {
  key: string
  name: string
  period_value: number
  period_unit: 'day' | 'month'
  checklist: string
}

/** The state of the plan of a class: it runs, it is paused or it has ended. */
export type PlanStatus = 'active' | 'paused' | 'ended'

/** One equipment class as the server shows it (`Letflow.Modules.Maintenance.Classes`). */
export interface MaintenanceClass {
  id: string
  code: string
  name: string
  active: boolean
  plan_status: PlanStatus
  plan_resumed_on: string | null
  work_types: WorkType[]
  created_at: string
  /** The number of the cards of this class; only the read of one class carries it. */
  card_count?: number
}

export interface ClassPage {
  rows: MaintenanceClass[]
  next_cursor: string | null
}

/** The answer of the plan write: the class with its new plan status. The server sends these six fields only
 *  (its class view of a plan), so the type refuses the fields the server does not send — `work_types` and
 *  `created_at` belong to the read of a class, not to this answer. */
export interface PlanClassView {
  id: string
  code: string
  name: string
  active: boolean
  plan_status: PlanStatus
  plan_resumed_on: string | null
}

/** The filters of the due-work calendar (BP-MAINTENANCE-30). `type` is the server's own filter
 *  (`corrective` / `preventive`); `planId` is the id of the class the plan of the order came from. */
export interface CalendarFilter {
  type?: string
  planId?: string
}

/** The exception of one work type of a card: the work does not apply to this item, or it repeats on its own
 *  period. The shape is the one the route accepts (`Classes.check_exception/1`). */
export type ClassException = { excluded: true } | { period_value: number; period_unit: 'day' | 'month' }

/** The body of the link of a card to a class: a null `class_id` unlinks the card. */
export interface LinkCardBody {
  class_id: string | null
  exceptions: Record<string, ClassException>
}

/** The answer of the link: the card, its class, its exceptions and the date of the link. */
export interface CardClassLink {
  card_id: string
  class_id: string | null
  exceptions: Record<string, ClassException>
  linked_on: string | null
  work_anchors: Record<string, string>
}
/** M-6: the company setting `combine_mode` of the module (D-269): how the works of different periods combine on
 *  one due date. `absorb`: the longer work includes the shorter ones (one visit); `add_up`: every work is its own
 *  entry. The server owns the list; the screen shows the two. */
export const COMBINE_MODES = ['absorb', 'add_up'] as const
export type CombineMode = (typeof COMBINE_MODES)[number]

/** The body of a new equipment class (M-6): the code, the name and the work types it repeats. */
export interface CreateClassBody {
  code: string
  name: string
  work_types: WorkType[]
}

/** The body of a change of a class: the whole document. The code never changes, so it is not among the
 *  keys — the server refuses every other key. */
export interface UpdateClassBody {
  name: string
  work_types: WorkType[]
  active: boolean
}

export const MOVE_SCOPES = ['this_date', 'series'] as const
export type MoveScope = (typeof MOVE_SCOPES)[number]

export interface MoveDueBody {
  work_key: string
  due_date: string
  new_date: string
  scope: MoveScope
  reason?: string
}

export interface MoveDueView {
  planned_date: string
  order_id: string | null
  changed: boolean
}

/** The last reading of one meter (`Letflow.Modules.Maintenance.Meters`): the value, when it was read and by whom. */
export interface MeterLast {
  value: string
  read_at: string
  read_by: string
  read_by_name: string | null
  correction: boolean
}

/** One meter of an equipment card. */
export interface MeterRow {
  id: string
  asset_card_id: string
  code: string
  name: string | null
  unit: string
  active: boolean
  created_at: string
  /** The last reading of this meter, or null when it has none yet. */
  last: MeterLast | null
}

/** The meters of one equipment card (`GET /cards/:id/meters`). */
export interface CardMeters {
  card: RequestAsset
  meters: MeterRow[]
}

/** One reading of a meter (a reading is never edited; a correction is a new flagged reading). */
export interface MeterReading {
  id: string
  meter_id: string
  value: string
  read_at: string
  read_by: string
  read_by_name: string | null
  note: string | null
  correction: boolean
  previous_value: string | null
  created_at: string
}

/** The body of one reading: the value, the moment of the reading (the server takes now when it is absent), a note
 *  and the flag that marks the entry as the correction of a wrong reading (a correction needs a note). */
export interface EnterReadingBody {
  value: string
  read_at?: string
  note?: string
  correction?: boolean
}

/** M-7 B (REQ-916, BP-MAINTENANCE-26): the summary of one run of the plans (`POST /plans/run`). The server
 *  sends exactly these keys (`Letflow.Modules.Maintenance.Plans.summarize/5`): the day of the run, the horizon
 *  of the company, the combine mode and the counts of the run. */
export interface PlanRunSummary {
  /** The day of the run (the server stamps it). */
  run_on: string
  /** The last day of the horizon of the run. */
  until: string
  /** The combine mode of the company (how the works of one date combine into one order). */
  combine_mode: CombineMode
  /** The orders the run made. */
  made: number
  /** The orders that existed already: the same plan item and the same due date make no second order. */
  existing: number
  /** The plan items that wait for the next run: they are over the caps of the class or of the run. */
  waiting: number
  /** The periods the run skipped (the last-period rule after a long stop). */
  skipped_periods: number
  /** The cards that were retired: no order was made for them. */
  cards_inactive: number
  /** The entries that could not be made (the server sends a few of them only). */
  failed: PlanRunFailure[]
  /** The number of the entries that could not be made (it can be more than the list above). */
  failed_count: number
  /** What made the run: `manual` for the button of the screen, `sweep` for the daily sweep. */
  trigger: string
}

/** One entry of the `failed` list of a run: the card, the work, the date and the reason of the server (a word of
 *  its own vocabulary — the screen shows it in the words of the catalogue, never the raw code). */
export interface PlanRunFailure {
  asset_card_id: string
  work_key: string
  date: string
  reason: string
}

export const maintenanceApi = {
  /** M-7 B (REQ-916): makes the orders of every due date inside the horizon now. The body is EMPTY — the route
   *  refuses every key — and the answer is the summary of the run. */
  runPlans: () => client.post<PlanRunSummary>(`${BASE}/plans/run`, {}),
  /** M-10: the orders planned in `from..until` (inclusive, at most 62 days). Read only. The filters of the
   *  calendar are the server's own: `type` and `plan_id` (the class the plan of the order came from). */
  plannedOrders: (from: string, until: string, filter?: CalendarFilter) => {
    const q = new URLSearchParams()
    q.set('planned_from', from)
    q.set('planned_until', until)
    q.set('limit', '200')
    if (filter?.type) q.set('type', filter.type)
    if (filter?.planId) q.set('plan_id', filter.planId)
    return client.get<OrderListPage>(`${BASE}/orders?${q.toString()}`)
  },
  /** M-10: the plan dates in `from..until` that have no order yet. Read only. `classId` narrows the rows to
   *  the classes of one plan (the server refuses a malformed id with `invalid_range`). */
  dueItems: (from: string, until: string, classId?: string) => {
    const q = new URLSearchParams()
    q.set('from', from)
    q.set('until', until)
    if (classId) q.set('class_id', classId)
    return client.get<DueView>(`${BASE}/plans/due?${q.toString()}`)
  },
  cardPlan: (cardId: string) => client.get<CardPlan>(`${BASE}/cards/${seg(cardId)}/plan`),
  /** M-9: moves one next due date; the body carries exactly the keys of the route. */
  moveDue: (cardId: string, body: MoveDueBody) => client.post<MoveDueView>(`${BASE}/cards/${seg(cardId)}/plan/move`, body),
  /** The requests newest first; `status` is the server-side filter (all, new, ordered, rejected). */
  list: (status: string, cursor?: string) => {
    const q = new URLSearchParams()
    if (status !== '') q.set('status', status)
    if (cursor) q.set('cursor', cursor)
    const query = q.toString()
    return client.get<RequestListPage>(`${BASE}/requests${query === '' ? '' : `?${query}`}`)
  },
  get: (id: string) => client.get<MaintenanceRequest>(`${BASE}/requests/${seg(id)}`),
  create: (body: CreateRequestBody, key: string) =>
    client.post<MaintenanceRequest>(`${BASE}/requests`, { ...body, idempotency_key: key }),
  reject: (id: string, reason: string) => client.post<MaintenanceRequest>(`${BASE}/requests/${seg(id)}/reject`, { reason }),
  /** REQ-896: the orders newest first; `status`, `asset_card_id` and `type` are server-side filters. */
  listOrders: (filters: { status: string; assetCardId: string; type: string }, cursor?: string) => {
    const q = new URLSearchParams()
    if (filters.status !== '') q.set('status', filters.status)
    if (filters.assetCardId !== '') q.set('asset_card_id', filters.assetCardId)
    if (filters.type !== '') q.set('type', filters.type)
    if (cursor) q.set('cursor', cursor)
    const query = q.toString()
    return client.get<OrderListPage>(`${BASE}/orders${query === '' ? '' : `?${query}`}`)
  },
  getOrder: (id: string) => client.get<MaintenanceOrder>(`${BASE}/orders/${seg(id)}`),
  /** One POST with exactly the keys of the source: `request_id`, or the card, description and urgency. */
  makeOrder: (body: CreateOrderBody, key: string) =>
    client.post<MaintenanceOrder>(`${BASE}/orders`, { ...body, idempotency_key: key }),
  assignOrder: (id: string, userId: string) =>
    client.post<MaintenanceOrder>(`${BASE}/orders/${seg(id)}/assign`, { user_id: userId }),
  /** REQ-896: the work order made from a request; the order copies its card, description and urgency. */
  createOrder: (requestId: string, key: string) =>
    client.post<{ id: string; number: string | null }>(`${BASE}/orders`, { request_id: requestId, idempotency_key: key }),
  listPhotos: (id: string) => client.get<{ photos: MaintenancePhoto[] }>(`${BASE}/requests/${seg(id)}/photos`),
  /** Multipart: `original` required, `thumbnail` and `caption` optional (the shape of the card photo upload). */
  uploadPhoto: (id: string, original: Blob, caption = '') => {
    const form = new FormData()
    form.append('original', original, 'photo.jpg')
    if (caption !== '') form.append('caption', caption)
    return client.post<MaintenancePhoto>(`${BASE}/requests/${seg(id)}/photos`, form)
  },
  photoContent: (id: string, photoId: string, kind: 'original' | 'thumbnail') =>
    client.getBlob(`${BASE}/requests/${seg(id)}/photos/${seg(photoId)}/${kind}`),
  /** M-8: the meters of one equipment card with the last reading of each. Read only. */
  cardMeters: (cardId: string) => client.get<CardMeters>(`${BASE}/cards/${seg(cardId)}/meters`),
  /** M-8: enters ONE reading; the body carries exactly the keys of the route and the idempotency key. */
  enterReading: (meterId: string, body: EnterReadingBody, key: string) =>
    client.post<MeterReading>(`${BASE}/meters/${seg(meterId)}/readings`, { ...body, idempotency_key: key }),
  /** M-6: the classes sorted by code; `active` is the server-side filter, `cursor` the last code. */
  listClasses: (active?: boolean, cursor?: string) => {
    const q = new URLSearchParams()
    if (active !== undefined) q.set('active', active ? 'true' : 'false')
    if (cursor) q.set('cursor', cursor)
    const query = q.toString()
    return client.get<ClassPage>(`${BASE}/classes${query === '' ? '' : `?${query}`}`)
  },
  /** M-6: one class with the number of the cards linked to it. */
  getClass: (id: string) => client.get<MaintenanceClass>(`${BASE}/classes/${seg(id)}`),
  /** M-6: creates a class; the idempotency key travels in the body (the route pops it and replays it). */
  createClass: (body: CreateClassBody, key: string) =>
    client.post<MaintenanceClass>(`${BASE}/classes`, { ...body, idempotency_key: key }),
  /** M-6: changes a class; the body is exactly `name`, `work_types` and `active`. */
  updateClass: (id: string, body: UpdateClassBody) =>
    client.put<MaintenanceClass>(`${BASE}/classes/${seg(id)}`, body),
  /** M-7 B (REQ-916): the status of the plan of a class; the body carries exactly the key `status`.
   *  The answer is the class with its new plan status; the server sends no work types and no creation date
   *  here (its class view of a plan), so the answer is typed `PlanClassView` and a caller must not read
   *  them from it. */
  setPlanStatus: (classId: string, status: PlanStatus) =>
    client.put<PlanClassView>(`${BASE}/classes/${seg(classId)}/plan`, { status }),
  /** M-6: links the card to a class (a null `class_id` unlinks it); the body carries exactly the keys of the
   *  route and no idempotency key (the route takes none). */
  linkCard: (cardId: string, body: LinkCardBody) =>
    client.put<CardClassLink>(`${BASE}/cards/${seg(cardId)}/class`, body),
  /** M-6: the STORED link of a card — the class it is linked to and the exceptions of the card. Read only:
   *  it answers what is stored, not what the plan of the card derives. */
  cardClass: (cardId: string) => client.get<CardClassLink>(`${BASE}/cards/${seg(cardId)}/class`),
  /** M-6: the company setting of the module (the combine mode). Read only. */
  getSettings: () => client.get<{ combine_mode: CombineMode }>(`${BASE}/settings`),
  /** M-6: the combine mode; the body carries exactly the key of the route (`combine_mode`). */
  putCombineMode: (mode: CombineMode) =>
    client.put<{ combine_mode: CombineMode }>(`${BASE}/settings`, { combine_mode: mode }),
}

/** M-7 B (REQ-916): the stored settings map of the module — the three caps of the plan engine and the combine
 *  mode the module writes itself. The route is the generic one of the tenant modules (a different base than the
 *  routes of the module), so the whole path is written here. */
export interface MaintenanceSettingsMap {
  /** The mode the module writes itself: the generic route refuses this key (422). */
  combine_mode?: string
  plan_horizon_days?: number
  plan_cap_per_class?: number
  plan_cap_per_run?: number
  [key: string]: unknown
}

/** The answer of the read of the settings map: the module and the stored map. */
export interface MaintenanceSettingsAnswer {
  module_id: string
  settings: MaintenanceSettingsMap
}

const TENANT_SETTINGS_PATH = '/api/v1/tenant/modules/maintenance/settings'

/** The stored settings map of the module. Read only. */
export const getModuleSettings = () => client.get<MaintenanceSettingsAnswer>(TENANT_SETTINGS_PATH)

/** The stored settings map of the module. The PUT replaces the WHOLE map: the caller reads the map first and
 *  sends every key back. The key `combine_mode` is written by the module itself and the route refuses it
 *  (422 "the module writes this setting itself"), so the caller drops it before the write. */
export const putModuleSettings = (map: MaintenanceSettingsMap) =>
  client.put<{ settings: MaintenanceSettingsMap }>(TENANT_SETTINGS_PATH, map)
