/** Reference dictionaries API client — slice 2 of 3 (T-4774; server: slice 1, `Letflow.Routers.Dictionaries`).
 *  GET /api/v1/dictionaries/:dictionary (`?all=true` lists hidden values too and needs TenantSettingsManage),
 *  GET /api/v1/dictionaries/:dictionary/:code (a hidden value stays readable), POST /api/v1/dictionaries/:dictionary
 *  and PUT /api/v1/dictionaries/:dictionary/:code (TenantSettingsManage). No call sends a tenant identifier: the
 *  server reads the tenant from the session (INV-10). */
import { client } from './client'

/** The four dictionaries of the platform, in the order the screen lists them. */
export const DICTIONARIES = ['countries', 'legal_document_types', 'state_organizations', 'education_levels'] as const
export type DictionaryName = (typeof DICTIONARIES)[number]

export interface DictionaryNames {
  kk: string
  ru: string
  en: string
}

export interface DictionaryValue {
  dictionary: string
  code: string
  names: DictionaryNames
  /** `system` = the versioned seed (read-only), `tenant` = a value the tenant administrator added. */
  origin: 'system' | 'tenant'
  active: boolean
  sort: number
  version: number | null
}

export interface DictionaryCreateBody {
  code: string
  names: DictionaryNames
  sort?: number
}

export interface DictionaryUpdateBody {
  names?: DictionaryNames
  sort?: number
  active?: boolean
}

/** One module field that holds a value of a dictionary (manifest key `dictionary_fields`, T-4788). */
export interface DictionaryUsageField {
  module: string
  entity_type: string
  field: string
}

/** GET /api/v1/dictionaries/usage/:dictionary (TenantSettingsManage): the fields and the countries of the system values. */
export interface DictionaryUsage {
  fields: DictionaryUsageField[]
  countries: string[]
}

const base = (dictionary: string) => `/api/v1/dictionaries/${encodeURIComponent(dictionary)}`

export const dictionariesApi = {
  list: (dictionary: string, all = false) =>
    client.get<{ items: DictionaryValue[] }>(`${base(dictionary)}${all ? '?all=true' : ''}`),
  usage: (dictionary: string) => client.get<DictionaryUsage>(`/api/v1/dictionaries/usage/${encodeURIComponent(dictionary)}`),
  get: (dictionary: string, code: string) =>
    client.get<DictionaryValue>(`${base(dictionary)}/${encodeURIComponent(code)}`),
  create: (dictionary: string, body: DictionaryCreateBody) => client.post<DictionaryValue>(base(dictionary), body),
  update: (dictionary: string, code: string, body: DictionaryUpdateBody) =>
    client.put<DictionaryValue>(`${base(dictionary)}/${encodeURIComponent(code)}`, body),
}

/** The name of a value in the UI language; English when the language has none. */
export function dictionaryValueName(value: Pick<DictionaryValue, 'names' | 'code'>, locale: string): string {
  const names = value.names as unknown as Record<string, string | undefined>
  return names[locale] || value.names.en || value.code
}
