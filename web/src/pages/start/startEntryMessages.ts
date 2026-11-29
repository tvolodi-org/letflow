/** T-3298 / T-3300 — texts of the "start a process" action: the page a menu entry opens and the Start button of the
 *  definition and instance pages. The ru and kk words are a machine draft. */
import type { FeedbackMessages } from '@/components/ui/feedbackMessages'
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { saveErrorText } from '@/utils/saveError'

export interface StartEntryCatalog {
  eyebrow: string
  lede: string
  start: string
  starting: string
  blocked: string
  loading: string
  unavailable: string
  failed: string
}

export const startEntryMessages: Record<UiLocale, StartEntryCatalog> = {
  en: {
    eyebrow: 'Start a process',
    lede: 'Starting creates a new instance of the process and opens its first task.',
    start: 'Start process',
    starting: 'Starting the process…',
    blocked: 'This process cannot be started now. An administrator has to activate it again.',
    loading: 'Loading the process',
    unavailable: 'This process cannot be started. Reload the page or contact your administrator.',
    failed: 'The process could not be started. Try again; if it keeps failing, contact your administrator.',
  },
  ru: {
    eyebrow: 'Запуск процесса',
    lede: 'Запуск создаёт новый экземпляр процесса и открывает его первую задачу.',
    start: 'Запустить процесс',
    starting: 'Процесс запускается…',
    blocked: 'Сейчас этот процесс запустить нельзя. Администратор должен активировать его заново.',
    loading: 'Процесс загружается',
    unavailable: 'Этот процесс запустить нельзя. Обновите страницу или обратитесь к администратору.',
    failed: 'Не удалось запустить процесс. Повторите; если не получается, обратитесь к администратору.',
  },
  kk: {
    eyebrow: 'Процесті іске қосу',
    lede: 'Іске қосу процестің жаңа данасын жасап, оның бірінші тапсырмасын ашады.',
    start: 'Процесті бастау',
    starting: 'Процесс іске қосылуда…',
    blocked: 'Бұл процесті қазір іске қосу мүмкін емес. Әкімші оны қайта белсендіруі керек.',
    loading: 'Процесс жүктелуде',
    unavailable: 'Бұл процесті іске қосу мүмкін емес. Бетті жаңартыңыз немесе әкімшіге хабарласыңыз.',
    failed: 'Процесті іске қосу мүмкін болмады. Қайталаңыз; сәтсіздік қайталана берсе, әкімшіге хабарласыңыз.',
  },
}

/** The text of a refused or failed start. The server's wording never reaches the screen; an unknown definition and a
 *  definition the caller may not start answer the same 404 (INV-5), so they get the same text. */
export function startErrorText(err: unknown, m: StartEntryCatalog, feedback: FeedbackMessages): string {
  const status = (err as { status?: unknown } | null)?.status
  if (status === 403 || status === 404) return m.unavailable
  if (status === 429) return saveErrorText(err, feedback)
  return m.failed
}
