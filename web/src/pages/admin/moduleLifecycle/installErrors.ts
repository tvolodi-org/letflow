/** T-4505 — maps an install failure to a visible text that names the reason (en, ru, kk).
 *  Status and body come from `POST /api/v1/tenant/modules/:id/install` (lib/letflow/routers/tenant_modules.ex handle_install);
 *  the client keeps the whole body in `details` (`details.detail` is the server's text). */
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { INSTALLABLE_MODULES } from './moduleInstallInfo'

export interface InstallErrorTexts {
  needs: (id: string, list: string) => string
  installedMark: string
  notAvailable: string
  alreadyInstalled: string
  forbidden: string
  unreachable: string
  generic: string
}

export const installErrorTexts: Record<UiLocale, InstallErrorTexts> = {
  en: {
    needs: (id, list) => `${id} needs: ${list}. Install the missing ones, in this order.`,
    installedMark: 'already installed',
    notAvailable: 'This module is not available on this server.',
    alreadyInstalled: 'This module is already installed. The list was refreshed.',
    forbidden: 'You do not have access (needs Module management).',
    unreachable: 'The server did not answer; nothing was installed. Try again.',
    generic: 'The module was not installed. Try again.',
  },
  ru: {
    needs: (id, list) => `Для ${id} нужны: ${list}. Установите недостающие в этом порядке.`,
    installedMark: 'уже установлен',
    notAvailable: 'Этот модуль недоступен на этом сервере.',
    alreadyInstalled: 'Этот модуль уже установлен. Список обновлён.',
    forbidden: 'Нет доступа (нужно право «Управление модулями»).',
    unreachable: 'Сервер не ответил; ничего не установлено. Повторите.',
    generic: 'Модуль не установлен. Повторите.',
  },
  kk: {
    needs: (id, list) => `${id} үшін қажет: ${list}. Жетіспейтіндерді осы тәртіппен орнатыңыз.`,
    installedMark: 'орнатылған',
    notAvailable: 'Бұл модуль осы серверде қолжетімсіз.',
    alreadyInstalled: 'Бұл модуль орнатылған. Тізім жаңартылды.',
    forbidden: 'Қолжетімділік жоқ («Модульдерді басқару» құқығы қажет).',
    unreachable: 'Сервер жауап бермеді; ештеңе орнатылмады. Қайталаңыз.',
    generic: 'Модуль орнатылмады. Қайталаңыз.',
  },
}

/** All dependencies of `id` (transitive), in the install order of INSTALLABLE_MODULES. */
export function dependencyOrder(id: string): string[] {
  const out: string[] = []
  const visit = (m: string, depth: number) => {
    if (depth > 8) return
    for (const d of INSTALLABLE_MODULES.find((x) => x.id === m)?.dependsOn ?? []) {
      visit(d, depth + 1)
      if (!out.includes(d)) out.push(d)
    }
  }
  visit(id, 0)
  const at = (m: string) => {
    const i = INSTALLABLE_MODULES.findIndex((x) => x.id === m)
    return i < 0 ? INSTALLABLE_MODULES.length : i
  }
  return out.sort((a, b) => at(a) - at(b))
}

export function describeInstallError(
  err: unknown,
  id: string,
  installedIds: ReadonlySet<string>,
  locale: UiLocale,
  names: Record<string, string> = {},
): string {
  const x = installErrorTexts[locale]
  const e = err as { status?: unknown; details?: unknown } | null | undefined
  if (!e || typeof e !== 'object' || typeof e.status !== 'number') return x.unreachable
  const d = e.details && typeof e.details === 'object' ? (e.details as Record<string, unknown>) : {}
  const detail = typeof d.detail === 'string' ? d.detail : ''
  if (e.status === 404) return x.notAvailable
  if (e.status === 403) return x.forbidden
  if (e.status === 409) return x.alreadyInstalled
  if (e.status >= 500) return x.unreachable
  if (e.status === 422) {
    const named = /^missing dependency: (.+)$/.exec(detail)
    if (named) {
      const all = dependencyOrder(id)
      if (!all.includes(named[1])) all.push(named[1])
      const list = all
        .map((m) => `${names[m] ?? m}${installedIds.has(m) ? ` (${x.installedMark})` : ''}`)
        .join(', ')
      return x.needs(names[id] ?? id, list)
    }
    return detail || x.generic
  }
  return detail || x.generic
}
