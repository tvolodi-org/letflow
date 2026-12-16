/** Pure helpers of the Official forms screen (T-1983): the form registry, per-form state, reason codes,
 *  refusal places and error mapping. No React, no network. */
import type { OfficialFormTemplateMeta, TemplateAction, TemplateLocale, TemplateRefusal } from '@/api/officialFormTemplates'

export interface OfficialTemplateForm {
  id: string
  module: 'assets' | 'stock' | 'hr'
}

/** The shipped forms, module group then number. Test M1 pins the ids to `priv/print_forms`.
 *  The HR forms are shipped forms like the others: the tenant's own active copy of them is what
 *  the print of an HR order takes (`Letflow.Documents.OfficialFormTemplates`), so the screen lists
 *  them and the tenant can replace them with its own Word template. The month sheet (T-4415) is
 *  listed here too, but its grid is rendered by the platform (the print reads the KZ default
 *  layout, not a copy of the template), so the tenant's own copy of the sheet is not used by the
 *  print yet: the screen offers no template action for it and says why.
 *  The register of the HR order series (T-4592, `hr_order_register`) is a shipped form too: the
 *  print of the register takes the tenant's own active copy of it, so the screen lists it. */
export const OFFICIAL_TEMPLATE_FORMS: readonly OfficialTemplateForm[] = [
  { id: 'da1', module: 'assets' },
  { id: 'da2', module: 'assets' },
  { id: 'da3', module: 'assets' },
  { id: 'da4', module: 'assets' },
  { id: 'inv8', module: 'assets' },
  { id: 'inv10', module: 'stock' },
  { id: 'inv18', module: 'stock' },
  { id: 'z1', module: 'stock' },
  { id: 'z2', module: 'stock' },
  { id: 'z3', module: 'stock' },
  { id: 'z5', module: 'stock' },
  { id: 'z6', module: 'stock' },
  { id: 'z7', module: 'stock' },
  { id: 'hr_app_dismissal', module: 'hr' },
  { id: 'hr_app_hire', module: 'hr' },
  { id: 'hr_app_leave', module: 'hr' },
  { id: 'hr_contract', module: 'hr' },
  { id: 'hr_notice_dismissal', module: 'hr' },
  { id: 'hr_order_bonus', module: 'hr' },
  { id: 'hr_order_business_trip', module: 'hr' },
  { id: 'hr_order_cancel', module: 'hr' },
  { id: 'hr_order_dismissal_agreement', module: 'hr' },
  { id: 'hr_order_dismissal_probation', module: 'hr' },
  { id: 'hr_order_hire', module: 'hr' },
  { id: 'hr_order_leave', module: 'hr' },
  { id: 'hr_order_overtime', module: 'hr' },
  { id: 'hr_order_register', module: 'hr' },
  { id: 'hr_order_weekend_work', module: 'hr' },
  { id: 'hr_pers_sheet', module: 'hr' },
  { id: 'hr_tax_ded', module: 'hr' },
  { id: 'hr_timesheet', module: 'hr' },
]

/** The forms whose print the platform renders itself (T-4415): the month sheet is a GRID whose
 *  columns are data, so the print reads the KZ default layout and never an own copy of the
 *  template. A company template of such a form is not used by the print yet, so the screen offers
 *  no template action for it (the detail panel says why). */
export const PLATFORM_RENDERED_FORMS: readonly string[] = ['hr_timesheet']

/** Whether the print of the form reads the company's own template. */
export function usesCompanyTemplate(form: string): boolean {
  return !PLATFORM_RENDERED_FORMS.includes(form)
}

/** `FormTemplate.refusal_codes/0`; test M3 pins the list to the Elixir source. */
export const REFUSAL_CODES = [
  'unknown_form', 'too_large', 'infected', 'scan_unavailable', 'not_docx', 'zip_too_many_entries',
  'zip_bad_entry', 'zip_inflated_too_large', 'zip_ratio', 'forbidden_part', 'image_type', 'image_too_large',
  'macro_enabled', 'xml_unreadable', 'doctype', 'external_relationship', 'unsupported_reference',
  'field_code', 'tracked_change', 'data_binding', 'malformed_placeholder', 'placeholder_not_plain',
  'unknown_name', 'missing_legal', 'duplicate_legal', 'missing_data', 'repeat_row', 'column_order', 'total_place',
] as const

/** Reason codes per action; each matches the server rule `^[a-z][a-z0-9_]{0,63}$`. */
export const REASON_CODES: Record<TemplateAction, readonly string[]> = {
  activate: ['first_template', 'layout_change', 'correction', 'other'],
  retire: ['back_to_standard', 'draft_not_needed', 'other'],
  rollback: ['new_version_wrong', 'back_to_previous', 'other'],
}

export const TEMPLATE_LOCALES: readonly TemplateLocale[] = ['default', 'ru', 'kk']

export interface FormState {
  /** Active row per locale that has one. */
  active: OfficialFormTemplateMeta[]
  /** Newest draft, if any. */
  draft: OfficialFormTemplateMeta | null
}

export function rowsOf(rows: readonly OfficialFormTemplateMeta[], form: string): OfficialFormTemplateMeta[] {
  return rows
    .filter((r) => r.form === form)
    .sort((a, b) => TEMPLATE_LOCALES.indexOf(a.locale) - TEMPLATE_LOCALES.indexOf(b.locale) || b.version_no - a.version_no)
}

export function formState(rows: readonly OfficialFormTemplateMeta[]): FormState {
  const active = rows.filter((r) => r.status === 'active')
  const drafts = rows.filter((r) => r.status === 'draft').sort((a, b) => b.version_no - a.version_no)
  return { active, draft: drafts[0] ?? null }
}

/** The server's `:not_rollbackable` rule: only a retired row that was once active. */
export function rollbackable(row: Pick<OfficialFormTemplateMeta, 'status' | 'activated_at'>): boolean {
  return row.status === 'retired' && row.activated_at != null
}

export type PlaceKey = 'table' | 'row' | 'cell' | 'paragraph' | 'part'
const PLACE_KEYS: readonly PlaceKey[] = ['table', 'row', 'cell', 'paragraph', 'part']

/** The known keys of a refusal place, in reading order; unknown keys are ignored. */
export function placeParts(place: Record<string, unknown> | null): { key: PlaceKey; value: string }[] {
  if (place == null) return []
  const out: { key: PlaceKey; value: string }[] = []
  for (const key of PLACE_KEYS) {
    const v = place[key]
    if (typeof v === 'number' || (typeof v === 'string' && v !== '')) out.push({ key, value: String(v) })
  }
  return out
}

export function isKnownRefusalCode(code: string | null): code is (typeof REFUSAL_CODES)[number] {
  return code != null && (REFUSAL_CODES as readonly string[]).includes(code)
}

export function refusalMessageId(r: TemplateRefusal): string {
  return isKnownRefusalCode(r.code) ? `officialForms.refusal.${r.code}` : 'officialForms.refusal.unknown'
}

const CONFLICT_DETAILS: Record<string, string> = {
  'template is not a draft': 'not_a_draft',
  'template is already retired': 'not_retirable',
  'only a retired template that was once active can be rolled back to': 'not_rollbackable',
}

/** Message id of a failed transition (409 maps the server's fixed `detail`; the client keeps the body in `details`). */
export function conflictKey(err: unknown): string {
  const e = err as { status?: unknown; details?: { detail?: unknown } } | null
  if (e?.status === 409) {
    const detail = typeof e.details?.detail === 'string' ? e.details.detail : ''
    const known = CONFLICT_DETAILS[detail]
    return known ? `officialForms.error.${known}` : 'officialForms.error.changed'
  }
  if (e?.status === 403) return 'officialForms.error.forbidden'
  if (e?.status === 422) return 'officialForms.error.invalid'
  return 'officialForms.error.generic'
}

/** Message id of a failed upload that carries no refusal list. */
export function uploadErrorKey(err: unknown): string {
  const e = err as { status?: unknown } | null
  if (e?.status === 403) return 'officialForms.error.forbidden'
  if (e?.status === 422) return 'officialForms.error.invalid'
  return 'officialForms.error.generic'
}

const REASON_ID = /^[a-z][a-z0-9_]{0,63}$/
export function isReasonCode(code: string): boolean {
  return REASON_ID.test(code)
}

/** Message id of a stored reason code; null when this screen has no text for it (shown raw, mono). */
export function knownReasonId(code: string): string | null {
  if (code === 'superseded') return 'officialForms.reason.superseded'
  return (Object.values(REASON_CODES).some((l) => l.includes(code)) ? `officialForms.reason.${code}` : null)
}

/** File name from a Content-Disposition header, else the fallback. Only a plain `filename="..."` is read. */
export function fileNameOf(header: string | null, fallback: string): string {
  const m = header == null ? null : /filename="([^"\\/]{1,120})"/.exec(header)
  return m ? m[1] : fallback
}
