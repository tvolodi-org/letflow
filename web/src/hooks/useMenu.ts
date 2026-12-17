/** T-4630 (slice 1 of docs/bp/platform-side-menu.md) — the side-menu records of the signed-in person,
 *  from GET /api/v1/me/menu, and the merge of that answer with the modules' own lists.
 *  Until the answer is there, and when it fails, the shell draws the modules' own lists. */
import { useQuery } from '@tanstack/react-query'
import { meApi, type MenuResponse } from '@/api/me'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useAuth } from '@/auth/AuthContext'
import type { NavGroupRecord } from '@/components/layout/NavTree'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { getInstalledModuleNavItems, REGISTERED_MODULES } from '@/modules/registry'
import type { InstalledModule, ModuleNavItem } from '@/modules/types'

export function useMenu() {
  const { isAuthenticated } = useAuth()
  const meKeys = useTenantScopedQueryKeys().me

  return useQuery({
    queryKey: meKeys.menu(),
    queryFn: () => meApi.getMenu(),
    enabled: isAuthenticated,
  })
}

/** The installed modules' menu items in registry order. A module the answer names takes its items
 *  (and their words in `locale`) from the answer, also when none is visible; the others keep their own list. */
export function moduleMenuItems(
  installedModules: InstalledModule[],
  menu: MenuResponse | undefined,
  locale: UiLocale,
): (ModuleNavItem & { localizedLabel?: string; parent?: string; order?: number })[] {
  if (!Array.isArray(menu?.modules) || !Array.isArray(menu.items)) {
    return getInstalledModuleNavItems(installedModules)
  }
  return REGISTERED_MODULES.flatMap((definition) => {
    if (!installedModules.some((m) => m.module_id === definition.id)) return []
    if (!menu.modules.includes(definition.id)) return definition.navItems
    return menu.items
      .filter((item) => item.module === definition.id)
      .map((item) => ({ to: item.route, label: item.label.en, localizedLabel: item.label[locale], parent: item.parent, order: item.order, permission: item.permission }))
  })
}

/** The group records of the answer, with their words in `locale`. No answer, or one without groups: none, so
 *  every item is drawn flat (T-4631). */
export function moduleMenuGroups(menu: MenuResponse | undefined, locale: UiLocale): NavGroupRecord[] {
  if (!Array.isArray(menu?.groups)) return []
  return menu.groups.map((g) => ({ key: g.key, parent: g.parent, order: g.order, label: g.label[locale] }))
}
