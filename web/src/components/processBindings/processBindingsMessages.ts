/** Process binding B8 (T-4881) — the texts of the bind block, the list column and the module strip, per UI language.
 *  The kk texts are machine drafts until the owner's native check (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface ProcessBindingsMessages {
  blockTitle: string
  /** {key} is the module's standard process. */
  blockLede: string
  /** {key} {version}. */
  basedOn: string
  useStandard: string
  useCopy: string
  reasonLabel: string
  reasonHint: string
  save: string
  saving: string
  saved: string
  /** The copy is not active, so it cannot be bound. */
  needsActive: string
  loadFailed: string
  retry: string
  errLocked: string
  errNotThis: string
  errReason: string
  errNotFound: string
  errForbidden: string
  errGeneric: string
  colRuns: string
  runsStandard: string
  runsCopy: string
  /** {name} the copy. */
  stripTitle: string
  /** {version} {key}. */
  stripBasedOn: string
  /** {key} {version}. */
  stale: string
  goBack: string
  goingBack: string
  wentBack: string
}

export const processBindingsMessages: Record<UiLocale, ProcessBindingsMessages> = {
  en: {
    blockTitle: 'Use this copy for the module process',
    blockLede: 'Choose which version of "{key}" this company runs.',
    basedOn: 'Based on {key} version {version}',
    useStandard: 'The standard process',
    useCopy: 'This copy',
    reasonLabel: 'Reason',
    reasonHint: 'Why this company changes the process. It is kept in the change log.',
    save: 'Save',
    saving: 'Saving…',
    saved: 'The binding is saved',
    needsActive: 'Activate this copy first: only an active copy can be used.',
    loadFailed: 'The binding could not be loaded.',
    retry: 'Retry',
    errLocked: 'A locked step of the standard was changed in this copy. Make a new copy and change only the open steps.',
    errNotThis: 'This copy was not made from this standard process.',
    errReason: 'Write a reason.',
    errNotFound: 'This process is not a standard process of an installed module.',
    errForbidden: 'You are not allowed to change the process binding.',
    errGeneric: 'The binding was not saved. Try again.',
    colRuns: 'Runs',
    runsStandard: 'The standard',
    runsCopy: 'My copy',
    stripTitle: 'This company runs its own copy: {name}',
    stripBasedOn: 'Based on standard version {version} of {key}.',
    stale: 'The module standard is now version {version}; this copy was made from an older one.',
    goBack: 'Go back to the standard',
    goingBack: 'Going back…',
    wentBack: 'The standard process runs again',
  },
  ru: {
    blockTitle: 'Использовать эту копию для процесса модуля',
    blockLede: 'Выберите, какая версия «{key}» работает в этой компании.',
    basedOn: 'Основано на {key}, версия {version}',
    useStandard: 'Стандартный процесс',
    useCopy: 'Эта копия',
    reasonLabel: 'Причина',
    reasonHint: 'Почему компания меняет процесс. Запись хранится в журнале изменений.',
    save: 'Сохранить',
    saving: 'Сохранение…',
    saved: 'Привязка сохранена',
    needsActive: 'Сначала активируйте копию: использовать можно только активную копию.',
    loadFailed: 'Не удалось загрузить привязку.',
    retry: 'Повторить',
    errLocked: 'В этой копии изменён закрытый шаг стандарта. Сделайте новую копию и меняйте только открытые шаги.',
    errNotThis: 'Эта копия сделана не из этого стандартного процесса.',
    errReason: 'Укажите причину.',
    errNotFound: 'Это не стандартный процесс установленного модуля.',
    errForbidden: 'У вас нет права менять привязку процесса.',
    errGeneric: 'Привязка не сохранена. Повторите попытку.',
    colRuns: 'Работает',
    runsStandard: 'Стандарт',
    runsCopy: 'Моя копия',
    stripTitle: 'Эта компания работает по своей копии: {name}',
    stripBasedOn: 'Основано на стандарте {key}, версия {version}.',
    stale: 'Стандарт модуля теперь версии {version}; эта копия сделана из более старой.',
    goBack: 'Вернуться к стандарту',
    goingBack: 'Возврат…',
    wentBack: 'Снова работает стандартный процесс',
  },
  kk: {
    blockTitle: 'Осы көшірмені модуль процесі үшін қолдану',
    blockLede: 'Осы компанияда «{key}» процесінің қай нұсқасы жұмыс істейтінін таңдаңыз.',
    basedOn: '{key} негізінде, нұсқа {version}',
    useStandard: 'Стандартты процесс',
    useCopy: 'Осы көшірме',
    reasonLabel: 'Себебі',
    reasonHint: 'Компания процесті неге өзгертеді. Жазба өзгерістер журналында сақталады.',
    save: 'Сақтау',
    saving: 'Сақталуда…',
    saved: 'Байланыс сақталды',
    needsActive: 'Алдымен көшірмені іске қосыңыз: тек белсенді көшірмені қолдануға болады.',
    loadFailed: 'Байланысты жүктеу мүмкін болмады.',
    retry: 'Қайталау',
    errLocked: 'Бұл көшірмеде стандарттың жабық қадамы өзгертілген. Жаңа көшірме жасап, тек ашық қадамдарды өзгертіңіз.',
    errNotThis: 'Бұл көшірме осы стандартты процестен жасалмаған.',
    errReason: 'Себебін жазыңыз.',
    errNotFound: 'Бұл орнатылған модульдің стандартты процесі емес.',
    errForbidden: 'Процесс байланысын өзгертуге құқығыңыз жоқ.',
    errGeneric: 'Байланыс сақталмады. Қайталап көріңіз.',
    colRuns: 'Жұмыс істейді',
    runsStandard: 'Стандарт',
    runsCopy: 'Менің көшірмем',
    stripTitle: 'Бұл компания өз көшірмесімен жұмыс істейді: {name}',
    stripBasedOn: '{key} стандартының {version} нұсқасы негізінде.',
    stale: 'Модуль стандарты қазір {version} нұсқада; бұл көшірме ескірек нұсқадан жасалған.',
    goBack: 'Стандартқа оралу',
    goingBack: 'Оралуда…',
    wentBack: 'Стандартты процесс қайта жұмыс істейді',
  },
}

export function fill(text: string, values: Record<string, string | number>): string {
  return text.replace(/\{(\w+)\}/g, (_m, k: string) => String(values[k] ?? ''))
}

/** The standard key a copy was made for: the copy button names a copy `<standard>-copy`. */
export function standardKeyOfCopy(name: string): string | null {
  const m = /^(.+?)(?:-copy)+$/.exec(name)
  return m ? (m[1] ?? null) : null
}

/** Map a refused write to its message. */
export function bindErrorText(err: unknown, m: ProcessBindingsMessages): string {
  const e = err as { status?: number; message?: string; code?: string } | null
  const text = `${e?.code ?? ''} ${e?.message ?? ''}`
  if (e?.status === 403) return m.errForbidden
  if (e?.status === 404) return m.errNotFound
  if (text.includes('locked_node_changed')) return m.errLocked
  if (text.includes('copy_not_of_this_key')) return m.errNotThis
  if (text.includes('invalid_reason')) return m.errReason
  return m.errGeneric
}
