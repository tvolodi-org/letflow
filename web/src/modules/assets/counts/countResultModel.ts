/** countResultModel — REQ-822 (K7c). Pure helpers of the count result: the decisions the server allows for a
 *  difference, the reason a decision needs, the drafts a signing makes, the signer texts and the refusal reasons ->
 *  message ids. The allowed decisions are the ones of `Letflow.Modules.Assets.CountResult` (`@allowed`). */
import { roleLabel } from '@/auth/access'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import type { CountResultLine, CountResultSigner } from './assetCounts.api'

export const DIFFERENCES = [
  'shortage',
  'location_mismatch',
  'responsible_mismatch',
  'surplus_registered_elsewhere',
  'surplus_unregistered',
  'surplus_no_card',
  'condition',
] as const
export type Difference = (typeof DIFFERENCES)[number]

export const DECISIONS = ['writeoff', 'handover', 'change', 'commission', 'no_register_change'] as const
export type Decision = (typeof DECISIONS)[number]

/** The decisions the server allows for each difference; the first one is the proposed one. */
export const ALLOWED: Record<Difference, readonly Decision[]> = {
  shortage: ['writeoff', 'no_register_change'],
  location_mismatch: ['handover', 'no_register_change'],
  responsible_mismatch: ['change', 'no_register_change'],
  surplus_registered_elsewhere: ['handover', 'no_register_change'],
  surplus_unregistered: ['commission', 'no_register_change'],
  surplus_no_card: ['no_register_change'],
  condition: ['no_register_change', 'writeoff'],
}

/** The decisions that make a draft document when the result is signed. */
export const DRAFT_DECISIONS: readonly Decision[] = ['writeoff', 'handover', 'change', 'commission']

export const isDraftDecision = (decision: string | null | undefined): boolean =>
  !!decision && (DRAFT_DECISIONS as readonly string[]).includes(decision)

/** The decisions of a line: what the server holds, else the proposed one. */
export const decisionOf = (line: CountResultLine): string => line.decision || line.proposed_decision

/** The choices of a line: the alternatives of its difference kind. One of them is plain text, not a choice. */
export const choicesOf = (line: CountResultLine): readonly Decision[] => ALLOWED[line.difference as Difference] ?? []

/** Whether the line offers a choice at all: only a difference with more than one decision does. */
export const hasChoice = (line: CountResultLine): boolean => choicesOf(line).length > 1

/** "No change in the register" needs a reason when it is saved: the server asks for one with every "no change"
 *  decision. The rule follows the decision the server holds and not the proposal: the proposal never moves, so a
 *  line that was saved as something else and is changed back to "no change" needs the reason too. A line that is
 *  not sent needs none: it keeps the proposal, nothing was changed, so there is nothing to save. */
export const needsReason = (line: CountResultLine, chosen: string): boolean =>
  chosen === 'no_register_change' && decisionOf(line) !== 'no_register_change'

/** The draft documents a signing makes: one per line whose decision is a write off, a hand over, a change or a
 *  commission. */
export const draftCount = (lines: readonly CountResultLine[]): number =>
  lines.filter((l) => isDraftDecision(decisionOf(l))).length

/** The default of the setting `count_signer_role` of the module: the role that signs when the tenant has no
 *  approval route. The catalogue has a word for it in every language. */
export const DEFAULT_SIGNING_ROLE = 'accountant'

/** The word of the role that signs: the catalogue's word for the default role of the module, the word of the
 *  platform's role list for a built-in role, the company's own name for a routing role of the company. */
export function signerRoleName(name: string, locale: UiLocale, catalogue: (id: string) => string): string {
  if (name === '') return ''
  if (name === DEFAULT_SIGNING_ROLE) return catalogue('assets.result.role.accountant')
  return roleLabel(name, locale)
}

/** The text that stands in place of the sign button: why this person cannot sign. The name of the role is added
 *  by the caller (it is a word, not an id). */
export function signerText(signer: CountResultSigner): { id: string } | null {
  if (signer.configured && signer.held) return null
  if (!signer.configured) return { id: 'assets.result.sign.roleNotConfigured' }
  if (signer.name === '') return { id: 'assets.result.sign.personNamed' }
  return { id: 'assets.result.sign.roleNotHeld' }
}

/** The 422 and 403 reasons of the result routes; each has a message `assets.result.reason.<reason>`. The three
 *  last ones are the refusals of the draft a decision makes: the ledger is busy, the department of the document is
 *  not valid, the document is not a draft. */
export const RESULT_REASONS = [
  'decision_invalid',
  'signer_role_not_configured',
  'signer_role_not_held',
  'result_too_large',
  'line_not_found',
  'count_state_invalid',
  'field_required',
  'field_invalid',
  'field_not_allowed',
  'draft_save_failed',
  'busy',
  'org_unit_invalid',
  'document_not_draft',
] as const

/** The reason of a failed call, as the server names it. */
export function resultReasonOf(err: unknown): string | null {
  const r = (err as { details?: { reason?: unknown } } | null | undefined)?.details?.reason
  return typeof r === 'string' ? r : null
}

/** The result line a refusal names; the server sends it with the refused draft. */
export function refusedLineOf(err: unknown): number | null {
  const n = (err as { details?: { line_no?: unknown } } | null | undefined)?.details?.line_no
  return typeof n === 'number' ? n : null
}

/** Message id of a failed call: its own reason, else forbidden / not found, else the fallback of the caller. The
 *  fallback is the wording of the action that failed: a refused decision says that the decision was not saved, a
 *  refused signing that the result was not signed. */
export function resultErrorId(err: unknown, fallback: string): string {
  const status = (err as { status?: unknown } | null | undefined)?.status
  const reason = resultReasonOf(err)
  if (reason !== null && (RESULT_REASONS as readonly string[]).includes(reason)) return `assets.result.reason.${reason}`
  if (status === 403) return 'assets.result.reason.forbidden'
  if (status === 404) return 'assets.result.reason.notFound'
  return fallback
}
