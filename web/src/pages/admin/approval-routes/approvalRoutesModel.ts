/** Pure helpers of the Approval routes screen (BP-PLATFORM-39 part C): names, summary, body, error mapping. */
import type { ApprovalRoute, ApprovalRouteBody, ApprovalRouteStage } from '@/api/approvalRoutes'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { approvalRoutesMessages } from './approvalRoutesMessages'

export type WhoKind = 'role' | 'user'

export interface RouteDraft {
  enabled: boolean
  kind: WhoKind
  role: string
  userId: string
  /** Kept as typed so "2.5" and "abc" can be refused. */
  howMany: string
  oneAction: boolean
  reason: string
}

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

export function draftFromRoute(r: ApprovalRoute): RouteDraft {
  const s = r.stages[0]
  const user = stageUser(s)
  return {
    enabled: r.stages.length > 0,
    kind: user !== null ? 'user' : 'role',
    role: stageRole(s) ?? '',
    userId: user ?? '',
    howMany: s ? String(s.how_many) : '1',
    oneAction: s?.one_action ?? false,
    reason: '',
  }
}

/** A whole number 1..20, or null. */
export function parseHowMany(v: string): number | null {
  if (!/^\d{1,2}$/.test(v.trim())) return null
  const n = Number(v.trim())
  return n >= 1 && n <= 20 ? n : null
}

/** The whole body (design 5.4): switch off clears the route; all four stage keys are always sent. */
export function buildBody(d: RouteDraft, stored: ApprovalRoute): ApprovalRouteBody {
  const reason = d.reason.trim()
  if (!d.enabled) return { stages: [], reason }
  const who = d.kind === 'role' ? { role: d.role } : { user_id: d.userId }
  const how = d.kind === 'user' ? 1 : (parseHowMany(d.howMany) ?? 0)
  return {
    stages: [
      {
        who,
        how_many: how,
        one_action: d.oneAction,
        distinct_from_earlier: stored.stages[0]?.distinct_from_earlier ?? false,
      },
    ],
    reason,
  }
}

export function isDirty(d: RouteDraft, stored: ApprovalRoute): boolean {
  // A stored route of several stages cannot be rebuilt from one draft: only clearing it is a change.
  if (stored.stages.length > 1) return !d.enabled
  return JSON.stringify(buildBody(d, stored).stages) !== JSON.stringify(stored.stages.map(normalise))
}

function normalise(s: ApprovalRouteStage): ApprovalRouteStage {
  return { who: s.who, how_many: s.how_many, one_action: s.one_action, distinct_from_earlier: s.distinct_from_earlier }
}

/** Message id of what is still missing before Save, or null when the draft is complete. */
export function missingKey(d: RouteDraft): string | null {
  if (d.enabled) {
    if (d.kind === 'role' && d.role.trim() === '') return 'approvalRoutes.missing.role'
    if (d.kind === 'user' && d.userId === '') return 'approvalRoutes.missing.user'
    if (d.kind === 'role' && parseHowMany(d.howMany) === null) return 'approvalRoutes.missing.howMany'
  }
  if (d.reason.trim() === '') return 'approvalRoutes.missing.reason'
  return null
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
