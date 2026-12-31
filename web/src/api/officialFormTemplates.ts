/** T-1983 — official-form templates API client (`Letflow.Routers.Documents`, permission OfficialFormTemplatesManage).
 *  Base /api/v1/documents/official-form-templates. Downloads are one-shot blobs, not queries. */
import { client } from './client'

const BASE = '/api/v1/documents/official-form-templates'

export type TemplateLocale = 'default' | 'ru' | 'kk'
export type TemplateStatus = 'draft' | 'active' | 'retired'

/** `render_template_meta/1` of the router; the wire name of the form id is `form`. */
export interface OfficialFormTemplateMeta {
  id: string
  form: string
  locale: TemplateLocale
  version_no: number
  status: TemplateStatus
  byte_size: number
  sha256: string
  rollback_of: string | null
  created_by: string | null
  activated_by: string | null
  activated_at: string | null
  retired_at: string | null
  reason_code: string | null
  inserted_at: string
  updated_at: string
  /** Sent by the upload answer: what the print will leave blank or print as typed. */
  summary?: { warnings?: TemplateWarning[] } | null
  /** The standard the copy was made from (REQ-944): 'unknown', or the 64-hex SHA-256 of the
   *  starter of the form as shipped. The tenant never supplies it. */
  standard_version: string
  /** True when the stored standard is known and differs from the standard as shipped today;
   *  false for 'unknown' (the platform cannot tell whether the standard moved). */
  standard_outdated: boolean
}

/** A warning of an upload: the template is stored, but a name of it prints blank or a mark prints as typed. */
export interface TemplateWarning {
  code: string
  name: string | null
  place: Record<string, unknown> | null
}

/** One refusal of the template check. Only closed-list names, never company text. */
export interface TemplateRefusal {
  code: string | null
  rule: string | null
  place: Record<string, unknown> | null
  name: string | null
  category: string | null
}

export interface FetchedTemplateFile {
  blob: Blob
  contentDisposition: string | null
}

export interface TemplateFieldEntry {
  name: string
  placeholder: string
  /** `en` is sent for the names that have an English caption. */
  caption: { ru: string; kk: string; en?: string } | null
  /** The same name in Kazakh and in Russian: `{{name.kk}}`, `{{name.ru}}`. */
  localized: string[]
}
export interface TemplateFieldGroup {
  group: 'constants' | 'company' | 'employee' | 'document' | 'table' | 'total' | 'signature' | 'legal'
  table: number | null
  entries: TemplateFieldEntry[]
}
export interface TemplateFields {
  form: string
  groups: TemplateFieldGroup[]
}

export type TemplateAction = 'activate' | 'retire' | 'rollback'

export const officialFormTemplatesApi = {
  // T-5464: `print_languages` says, per form, which languages come out of ONE file (the labour
  // contract: one Word file with a Kazakh and a Russian column). The screen shows one line for
  // such a form and knows no form name.
  // T-5472: `word_pdf` says that a form printed from a Word template also prints as PDF.
  list: () => client.get<{ templates: OfficialFormTemplateMeta[]; print_languages?: Record<string, string[]>; word_pdf?: boolean }>(BASE),
  upload: (form: string, locale: TemplateLocale, file: File) => {
    const body = new FormData()
    body.append('form', form)
    body.append('locale', locale)
    body.append('file', file)
    return client.post<OfficialFormTemplateMeta>(BASE, body)
  },
  transition: (id: string, action: TemplateAction, reasonCode: string) =>
    client.post<OfficialFormTemplateMeta>(`${BASE}/${encodeURIComponent(id)}/${action}`, { reason_code: reasonCode }),
  download: (id: string): Promise<FetchedTemplateFile> =>
    client.getBlob(`${BASE}/${encodeURIComponent(id)}/download`),
  preview: (id: string, lang: 'ru' | 'kk'): Promise<FetchedTemplateFile> =>
    client.getBlob(`${BASE}/${encodeURIComponent(id)}/preview`, { lang }),
  fields: (form: string) => client.get<TemplateFields>(`${BASE}/fields/${encodeURIComponent(form)}`),
  copyDefault: (form: string, locale: TemplateLocale) =>
    client.post<OfficialFormTemplateMeta>(`${BASE}/defaults/${encodeURIComponent(form)}/copy`, { locale }),
  starter: (form: string): Promise<FetchedTemplateFile> =>
    client.getBlob(`${BASE}/starter/${encodeURIComponent(form)}`),
}

/** The refusals of a 422 `template refused` answer (the body has no `errors` member, so the client keeps it whole in
 *  `details`), else null. Only the five known keys are read. */
export function refusalsOf(err: unknown): TemplateRefusal[] | null {
  const e = err as { status?: unknown; details?: { refusals?: unknown } } | null
  if (e?.status !== 422 || !Array.isArray(e.details?.refusals)) return null
  return (e.details.refusals as unknown[]).map((r) => {
    const o = (r ?? {}) as Record<string, unknown>
    const str = (v: unknown) => (typeof v === 'string' ? v : null)
    return {
      code: str(o.code),
      rule: str(o.rule),
      place: o.place != null && typeof o.place === 'object' ? (o.place as Record<string, unknown>) : null,
      name: str(o.name),
      category: str(o.category),
    }
  })
}

const CONSTANTS = '/api/v1/documents/official-form-constants'

/** A company constant (T-5365): a name and its value, plain and per language. `null` = not set. */
export interface TemplateConstant {
  id: string
  name: string
  value: string | null
  value_kk: string | null
  value_ru: string | null
  /** The name is one the system fills too: a set cell wins over the system value. */
  replaces_system_value: boolean
}

export type TemplateConstantInput = Pick<TemplateConstant, 'name' | 'value' | 'value_kk' | 'value_ru'>

export const templateConstantsApi = {
  list: () => client.get<{ constants: TemplateConstant[] }>(CONSTANTS),
  create: (input: TemplateConstantInput) => client.post<TemplateConstant>(CONSTANTS, input),
  update: (id: string, input: TemplateConstantInput) =>
    client.put<TemplateConstant>(`${CONSTANTS}/${encodeURIComponent(id)}`, input),
  remove: (id: string) => client.delete<void>(`${CONSTANTS}/${encodeURIComponent(id)}`),
}

/** The field and code of a 422 `constant refused` answer, else null. */
export function constantRefusalOf(err: unknown): { field: string; code: string } | null {
  const e = err as { status?: unknown; details?: unknown } | null
  if (e?.status !== 422 || !Array.isArray(e.details)) return null
  const first = (e.details as unknown[])[0] as { field?: unknown; code?: unknown } | undefined
  return typeof first?.field === 'string' && typeof first?.code === 'string' ? { field: first.field, code: first.code } : null
}
