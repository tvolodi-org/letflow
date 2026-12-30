/** Pure helpers of the Official forms screen (T-1983): the form registry, per-form state, reason codes,
 *  refusal places and error mapping. No React, no network. */
import type { OfficialFormTemplateMeta, TemplateAction, TemplateLocale, TemplateRefusal } from '@/api/officialFormTemplates'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { getModulesWithPrintForms } from '@/modules/registry'

export interface OfficialTemplateForm {
  id: string
  /** The id of the module that ships the form. */
  module: string
}

/** The shipped forms, module group then number. Each module lists its own forms in its folder
 *  (`ModuleDefinition.printForms`), so a new form adds no line here; test M1 pins the ids to `priv/print_forms`.
 *  The HR forms are shipped forms like the others: the tenant's own active copy of them is what the print of an
 *  HR order takes (`Letflow.Documents.OfficialFormTemplates`), so the screen lists them. */
export const OFFICIAL_TEMPLATE_FORMS: readonly OfficialTemplateForm[] = getModulesWithPrintForms().flatMap(
  (m) => m.printForms.forms.map((form) => ({ id: form.id, module: m.id })),
)

/** The forms whose print the platform renders itself (T-4415, `platformRendered` of the module's form): the print
 *  reads the KZ default layout and never an own copy of the template, so the screen offers no template action for
 *  such a form (the detail panel says why). */
export const PLATFORM_RENDERED_FORMS: readonly string[] = getModulesWithPrintForms().flatMap((m) =>
  m.printForms.forms.filter((form) => form.platformRendered).map((form) => form.id),
)

/** Whether the print of the form reads the company's own template. */
export function usesCompanyTemplate(form: string): boolean {
  return !PLATFORM_RENDERED_FORMS.includes(form)
}

/** `FormTemplate.refusal_codes/0`; test M3 pins the list to the Elixir source. */
export const REFUSAL_CODES = [
  'unknown_form', 'too_large', 'infected', 'scan_unavailable', 'not_docx', 'zip_too_many_entries',
  'zip_bad_entry', 'zip_inflated_too_large', 'zip_ratio', 'forbidden_part', 'image_type', 'image_too_large',
  'macro_enabled', 'xml_unreadable', 'doctype', 'external_relationship', 'unsupported_reference',
  'field_code', 'tracked_change', 'data_binding', 'outdated_wording',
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

/** The language the print reads the copy of a form in: ru and kk have a pair of their own, the
 *  other languages read the 'default' row (the rule of `active_for_print/3` on the server). */
export function printLocale(uiLocale: UiLocale): TemplateLocale {
  return uiLocale === 'ru' || uiLocale === 'kk' ? uiLocale : 'default'
}

/** The CURRENT COPY of a form (REQ-944): the ONE row the screen speaks of.
 *
 *  It is the ACTIVE row of the pair the print uses (the row of the language of the UI, else the
 *  active 'default' row); if the pair has no active row, the NEWEST DRAFT of that pair (the
 *  highest version number, the same language rule); if the form has neither (only retired rows
 *  or no row at all), it has no current copy and the screen says nothing about a standard. */
export function currentCopy(
  rows: readonly OfficialFormTemplateMeta[],
  form: string,
  uiLocale: UiLocale,
): OfficialFormTemplateMeta | null {
  const lang = printLocale(uiLocale)
  const ofForm = rows.filter((r) => r.form === form)
  const active =
    ofForm.find((r) => r.status === 'active' && r.locale === lang) ??
    ofForm.find((r) => r.status === 'active' && r.locale === 'default')
  if (active) return active
  const drafts = ofForm.filter((r) => r.status === 'draft')
  const newest = (locale: TemplateLocale) =>
    drafts.filter((r) => r.locale === locale).sort((a, b) => b.version_no - a.version_no)[0] ?? null
  return newest(lang) ?? newest('default')
}

/** The state of the standard of a copy (REQ-944): 'outdated' when the stored standard is known
 *  and differs from the standard as shipped today, 'unknown' when the platform does not know
 *  which standard the copy was made from, 'current' otherwise. The screen never hashes
 *  anything: the comparison is the flag of the row. */
export type StandardState = 'outdated' | 'unknown' | 'current'

export function standardState(
  row: Pick<OfficialFormTemplateMeta, 'standard_version' | 'standard_outdated'>,
): StandardState {
  if (row.standard_outdated) return 'outdated'
  if (row.standard_version === 'unknown') return 'unknown'
  return 'current'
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

/** The forms the platform ships as a finished Word file (T-5358): the download IS the standard
 *  form, so there is one download action and nothing to copy from a layout. */
export function isShippedTemplateForm(form: string): boolean {
  return form === 'hr_contract'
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
