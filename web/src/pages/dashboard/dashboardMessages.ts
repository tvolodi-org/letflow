/** Texts of the tenant home page, per UI language. Local on purpose: the page has no IntlProvider. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface DashboardMessages {
  tenantUnknown: string
  myTasks: string
  noTasks: string
  allTasks: string
  recentDefinitions: string
  openInstances: string
  noDefinitions: string
  /** The number of the tile when the list of the running processes is longer than the page it answers. */
  runningProcessesAtLeast: string
}

export const dashboardMessages: Record<UiLocale, DashboardMessages> = {
  en: {
    tenantUnknown: 'Company name could not be loaded. Contact your administrator.',
    myTasks: 'My tasks',
    noTasks: 'No tasks for you now.',
    allTasks: 'All my tasks',
    recentDefinitions: 'Recent Definitions',
    openInstances: 'Open the list',
    noDefinitions: 'No definitions yet.',
    runningProcessesAtLeast: 'At least {n} running processes',
  },
  ru: {
    tenantUnknown: 'Не удалось загрузить название организации. Обратитесь к администратору.',
    myTasks: 'Мои задачи',
    noTasks: 'Сейчас для вас нет задач.',
    allTasks: 'Все мои задачи',
    recentDefinitions: 'Последние определения',
    openInstances: 'Открыть список',
    noDefinitions: 'Определений пока нет.',
    runningProcessesAtLeast: 'Не менее {n} запущенных процессов',
  },
  kk: {
    tenantUnknown: 'Ұйым атауын жүктеу мүмкін болмады. Әкімшіге хабарласыңыз.',
    myTasks: 'Менің тапсырмаларым',
    noTasks: 'Қазір сізге тапсырма жоқ.',
    allTasks: 'Менің барлық тапсырмаларым',
    recentDefinitions: 'Соңғы анықтамалар',
    openInstances: 'Тізімді ашу',
    noDefinitions: 'Анықтамалар әзірге жоқ.',
    runningProcessesAtLeast: 'Кемінде {n} іске қосылған процестер',
  },
}
