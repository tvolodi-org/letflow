import { client } from './client'
import type { AccessInfo } from '@/auth/access/types'

export interface InstalledModule {
  module_id: string
  version: string
}

export interface InstalledModulesResponse {
  installed_modules: InstalledModule[]
}

/** GET /me/menu (T-4630): the menu records of the caller's installed modules that the caller may see. */
export interface MenuResponse {
  /** Installed modules that declare menu records, also when none of their items is visible. */
  modules: string[]
  /** The groups that hold at least one of the items (T-4631). Absent from an older server: the items draw flat. */
  groups?: { key: string; module: string; parent?: string; order: number; label: Record<'en' | 'ru' | 'kk', string> }[]
  items: { key: string; module: string; parent?: string; order: number; route: string; permission: string; label: Record<'en' | 'ru' | 'kk', string> }[]
}

export const meApi = {
  getMenu: () => client.get<MenuResponse>('/api/v1/me/menu'),
  listInstalledModules: () => client.get<InstalledModulesResponse>('/api/v1/me/modules'),
  /** GET /me/access (REQ-449): the caller's effective roles, permissions and platform-tenant flag. */
  getAccess: () => client.get<AccessInfo>('/api/v1/me/access'),
  /** Same call with an explicit token, for the login path where it is not installed yet. */
  getAccessWithToken: (token: string) => client.getWithToken<AccessInfo>('/api/v1/me/access', token),
}
