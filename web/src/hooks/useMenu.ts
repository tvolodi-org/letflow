/** T-4630 (slice 1 of docs/bp/platform-side-menu.md) — the side-menu records of the signed-in person,
 *  from GET /api/v1/me/menu, and the merge of that answer with the modules' own lists.
 *  T-4711: a module has no list of its own in the web any more: its items are the `:menu` of its manifest. Until the
 *  answer is there, and when it fails, no module item is drawn (the core entries stay). */
import { useQuery } from '@tanstack/react-query'
import { meApi, type MenuResponse } from '@/api/me'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { useAuth } from '@/auth/AuthContext'
import type { NavGroupRecord } from '@/components/layout/NavTree'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { REGISTERED_MODULES } from '@/modules/registry'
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

/** The installed modules' menu items in registry order (the order the shell always had). A module the answer does not
 *  name has no entry. Its words come in `locale`. */
export function moduleMenuItems(
  installedModules: InstalledModule[],
  menu: MenuResponse | undefined,
  locale: UiLocale,
): (ModuleNavItem & { localizedLabel?: string; parent?: string; order?: number })[] {
  if (!Array.isArray(menu?.modules) || !Array.isArray(menu.items)) return []
  return REGISTERED_MODULES.flatMap(({ id }) =>
    !installedModules.some((m) => m.module_id === id) || !menu.modules.includes(id)
      ? []
      : menu.items
        .filter((item) => item.module === id)
        .map((item) => ({ to: item.route, label: item.label.en, localizedLabel: item.label[locale], parent: item.parent, order: item.order, permission: item.permission })),
  )
}

/** The group records of the answer, with their words in `locale`. No answer, or one without groups: none, so
 *  every item is drawn flat (T-4631). */
export function moduleMenuGroups(menu: MenuResponse | undefined, locale: UiLocale): NavGroupRecord[] {
  if (!Array.isArray(menu?.groups)) return []
  return menu.groups.map((g) => ({ key: g.key, parent: g.parent, order: g.order, label: g.label[locale] }))
}
