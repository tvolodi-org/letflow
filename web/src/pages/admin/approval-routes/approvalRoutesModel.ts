/** Pure helpers of the Approval routes screen (BP-PLATFORM-40 part 2D): names, summary, body, error mapping.
 *  A route is a LIST of stages (1..5, the server's own cap), each with its own who, how many and options. */
import type { ApprovalRoute, ApprovalRouteBody, ApprovalRouteStage } from '@/api/approvalRoutes'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { approvalRoutesMessages } from './approvalRoutesMessages'

export type WhoKind = 'role' | 'user'

/** The cap of the server (lib/letflow/approval/routes.ex @max_stages). The screen does not invent another. */
export const MAX_STAGES = 5

/** One stage of the draft: who approves, how many of them, and the two options. */
export interface StageDraft {
  kind: WhoKind
  role: string
  userId: string
  /** Kept as typed so "2.5" and "abc" can be refused. */
  howMany: string
  oneAction: boolean
  distinctFromEarlier: boolean
}

export interface RouteDraft {
  enabled: boolean
  stages: StageDraft[]
  reason: string
}

/** A partial draft: the harness fills a few fields of a stage, not all of them. */
export type RouteDraftPatch = Partial<Omit<RouteDraft, 'stages'>> & { stages?: Partial<StageDraft>[] }

function catalog(id: string, locale: UiLocale): string | null {
  const m = approvalRoutesMessages[locale]
  return Object.hasOwn(m, id) ? m[id] : null
}

/** Module display name: the catalog name of a shipped module, else the id itself. */
export function moduleName(moduleId: string, locale: UiLocale): string {
  return catalog(`approvalRoutes.module.${moduleId}`, locale) ?? moduleId
}

export function stageRole(s: ApprovalRouteStage | undefined): string | null {
  return s && 'role' in s.who ? s.who.role : null
}
export function stageUser(s: ApprovalRouteStage | undefined): string | null {
  return s && 'user_id' in s.who ? s.who.user_id : null
}

/** A new stage: a role nobody is picked yet, one person, no options. */
export function emptyStage(): StageDraft {
  return { kind: 'role', role: '', userId: '', howMany: '1', oneAction: false, distinctFromEarlier: false }
}

/** One stored stage as a draft stage. */
export function stageDraft(s: ApprovalRouteStage): StageDraft {
  const user = stageUser(s)
  return {
    kind: user !== null ? 'user' : 'role',
    role: stageRole(s) ?? '',
    userId: user ?? '',
    howMany: String(s.how_many),
    oneAction: s.one_action,
    distinctFromEarlier: s.distinct_from_earlier,
  }
}

/** The whole route as a draft: every stored stage, in the stored order. */
export function draftFromRoute(r: ApprovalRoute): RouteDraft {
  return {
    enabled: r.stages.length > 0,
    stages: r.stages.map(stageDraft),
    reason: '',
  }
}

/** The harness draft merged into the stored route (the screenshot tool cannot click). */
export function applyDraft(base: RouteDraft, patch?: RouteDraftPatch): RouteDraft {
  if (!patch) return base
  const stages = patch.stages?.map((s) => ({ ...emptyStage(), ...s }))
  return { ...base, ...patch, stages: stages ?? base.stages }
}

/** A whole number 1..20, or null. */
export function parseHowMany(v: string): number | null {
  if (!/^\d{1,2}$/.test(v.trim())) return null
  const n = Number(v.trim())
  return n >= 1 && n <= 20 ? n : null
}

/** The whole body (design 5.4): switch off clears the route; every stage sends all four keys. */
export function buildBody(d: RouteDraft): ApprovalRouteBody {
  const reason = d.reason.trim()
  if (!d.enabled) return { stages: [], reason }
  return { stages: d.stages.map(stageBody), reason }
}

function stageBody(s: StageDraft): ApprovalRouteStage {
  const who = s.kind === 'role' ? { role: s.role } : { user_id: s.userId }
  const how = s.kind === 'user' ? 1 : (parseHowMany(s.howMany) ?? 0)
  return {
    who,
    how_many: how,
    one_action: s.oneAction,
    distinct_from_earlier: s.distinctFromEarlier,
  }
}

/** The draft against the stored route: the whole list is compared, stage by stage. */
export function isDirty(d: RouteDraft, stored: ApprovalRoute): boolean {
  if (!d.enabled) return stored.stages.length > 0
  if (d.stages.length === 0) return true
  return JSON.stringify(buildBody(d).stages) !== JSON.stringify(stored.stages.map(normalise))
}

function normalise(s: ApprovalRouteStage): ApprovalRouteStage {
  return { who: s.who, how_many: s.how_many, one_action: s.one_action, distinct_from_earlier: s.distinct_from_earlier }
}

/** Message id of what is still missing before Save, or null when the draft is complete.
 *  The first incomplete stage is the one named. */
export function missingKey(d: RouteDraft): string | null {
  if (d.enabled) {
    if (d.stages.length === 0) return 'approvalRoutes.missing.stage'
    for (const s of d.stages) {
      if (s.kind === 'role' && s.role.trim() === '') return 'approvalRoutes.missing.role'
      if (s.kind === 'user' && s.userId === '') return 'approvalRoutes.missing.user'
      if (s.kind === 'role' && parseHowMany(s.howMany) === null) return 'approvalRoutes.missing.howMany'
    }
  }
  if (d.reason.trim() === '') return 'approvalRoutes.missing.reason'
  return null
}

/** One stage changed. */
export function updateStage(d: RouteDraft, index: number, patch: Partial<StageDraft>): RouteDraft {
  return { ...d, stages: d.stages.map((s, i) => (i === index ? { ...s, ...patch } : s)) }
}

/** A stage is added at the end; the cap of the server is the cap of the screen. */
export function addStage(d: RouteDraft): RouteDraft {
  if (d.stages.length >= MAX_STAGES) return d
  return { ...d, stages: [...d.stages, emptyStage()] }
}

/** A stage moves one place up or down; the order of the route is the order of the stages. */
export function moveStage(d: RouteDraft, index: number, delta: number): RouteDraft {
  const to = index + delta
  if (index < 0 || index >= d.stages.length || to < 0 || to >= d.stages.length) return d
  const stages = [...d.stages]
  const [moved] = stages.splice(index, 1)
  stages.splice(to, 0, moved)
  return { ...d, stages }
}

/** A stage is removed. The last stage stays: the switch off is what clears the route. */
export function removeStage(d: RouteDraft, index: number): RouteDraft {
  if (d.stages.length <= 1) return d
  return { ...d, stages: d.stages.filter((_, i) => i !== index) }
}

export type FieldTarget = 'howMany' | 'role' | 'user' | 'reason' | 'banner'
export interface SaveError {
  field: FieldTarget
  key: string
}

/** Where and in which words a failed save is shown. The code is `details.detail` (RFC 9457 body kept by the client). */
export function saveError(err: unknown): SaveError {
  const e = err as { status?: unknown; details?: { detail?: unknown } } | null
  const detail = typeof e?.details?.detail === 'string' ? e.details.detail : null
  switch (detail) {
    case 'not_enough_holders':
      return { field: 'howMany', key: 'approvalRoutes.error.not_enough_holders' }
    case 'unknown_role':
      return { field: 'role', key: 'approvalRoutes.error.unknown_role' }
    case 'unknown_user':
      return { field: 'user', key: 'approvalRoutes.error.unknown_user' }
    case 'invalid_how_many':
      return { field: 'howMany', key: 'approvalRoutes.error.invalid_how_many' }
    case 'invalid_reason':
      return { field: 'reason', key: 'approvalRoutes.error.invalid_reason' }
    case 'unknown_module':
      return { field: 'banner', key: 'approvalRoutes.error.unknown_module' }
    case 'too_many_stages':
    case 'stage_conflict':
    case 'invalid_stage':
    case 'invalid_body':
      return { field: 'banner', key: 'approvalRoutes.error.shape' }
    case 'concurrent_change':
      return { field: 'banner', key: 'approvalRoutes.error.concurrent_change' }
    default:
  }
  if (e?.status === 409) return { field: 'banner', key: 'approvalRoutes.error.concurrent_change' }
  if (e?.status === 403) return { field: 'banner', key: 'approvalRoutes.error.forbidden' }
  return { field: 'banner', key: 'approvalRoutes.error.generic' }
}

/** One-line summary of who approves, for the list. */
export function routeSummary(
  r: ApprovalRoute,
  t: (id: string, values?: Record<string, string | number>) => string,
): string {
  let s: string
  if (r.stages.length === 0) s = t('approvalRoutes.summary.none')
  else if (r.stages.length > 1) s = t('approvalRoutes.summary.stages', { n: r.stages.length })
  else {
    const st = r.stages[0]
    const role = stageRole(st)
    s = role !== null ? t('approvalRoutes.summary.role', { role, n: st.how_many }) : t('approvalRoutes.summary.user')
  }
  return r.installed ? s : `${s} ${t('approvalRoutes.summary.notInstalled')}`
}
