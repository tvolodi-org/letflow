/** assetsSettings.api — T-4249 / BP-ASSETS-19 (A9). The stored settings map of the assets module. The PUT replaces the
 *  whole map, so the screen reads the map first and sends every key back. No call sends a tenant identifier. */
import { client } from '@/api/client'

const PATH = '/api/v1/tenant/modules/assets/settings'

/** The six keys of the module schema (all optional). Any other key the row holds is carried through untouched. */
export interface AssetsSettingsMap {
  currency?: string
  expiry_reminder_lead_days?: number
  count_enabled?: boolean
  count_signer_role?: string
  count_freeze_limit_minutes?: number
  storekeeper_grants?: string[]
  [key: string]: unknown
}

export interface AssetsSettingsAnswer {
  module_id: string
  settings: AssetsSettingsMap
}

export const assetsSettingsApi = {
  get: () => client.get<AssetsSettingsAnswer>(PATH),
  put: (map: AssetsSettingsMap) => client.put<{ settings: AssetsSettingsMap }>(PATH, map),
}
