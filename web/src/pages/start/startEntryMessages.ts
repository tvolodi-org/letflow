/** T-3298 — texts of the page a "start a process" menu entry opens. The ru and kk words are a machine draft. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface StartEntryCatalog {
  eyebrow: string
  lede: string
  /** `{page}` is the menu name of Instances, `{button}` its start button, `{name}` the process name to keep. */
  how: string
  open: string
  blocked: string
  loading: string
}

export const startEntryMessages: Record<UiLocale, StartEntryCatalog> = {
  en: {
    eyebrow: 'Start a process',
    lede: 'Starting directly from the menu is not available yet.',
    how: 'To start it now, open {page}, press "{button}" and keep the process name {name}.',
    open: 'Open the list',
    blocked: 'This process cannot be started now. An administrator has to activate it again.',
    loading: 'Loading the process',
  },
  ru: {
    eyebrow: 'Запуск процесса',
    lede: 'Запуск прямо из меню пока недоступен.',
    how: 'Чтобы запустить сейчас, откройте раздел «{page}», нажмите «{button}» и оставьте имя процесса {name}.',
    open: 'Открыть список',
    blocked: 'Сейчас этот процесс запустить нельзя. Администратор должен активировать его заново.',
    loading: 'Загрузка процесса',
  },
  kk: {
    eyebrow: 'Процесті іске қосу',
    lede: 'Мәзірден тікелей іске қосу әзірге қолжетімсіз.',
    how: 'Қазір іске қосу үшін «{page}» бөлімін ашып, «{button}» түймесін басыңыз да, {name} процесс атауын қалдырыңыз.',
    open: 'Тізімді ашу',
    blocked: 'Бұл процесті қазір іске қосу мүмкін емес. Әкімші оны қайта белсендіруі керек.',
    loading: 'Процесс жүктелуде',
  },
}
