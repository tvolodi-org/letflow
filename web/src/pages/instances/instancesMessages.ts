/** Empty-list texts of the Instances board, per UI language (T-1553). The kk texts are machine drafts
 *  until the owner's native check (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { GLOSSARY } from '@/i18n/glossary'

export interface InstancesMessages {
  empty: string
  emptyHint: string
  title: string
  startInstance: string
  lastRefreshed: string
  notRefreshed: string
  refresh: string
  refreshing: string
  statusActive: string
  statusCompleted: string
  statusCancelled: string
  statusError: string
  definition: string
  definitionPlaceholder: string
  usingActive: string
  colInstanceId: string
  colStatus: string
  colCorrelation: string
  colStarted: string
  colUpdated: string
  definitionName: string
  activeVersion: string
  loadingVersion: string
  correlationKey: string
  initialVariables: string
  cancel: string
  start: string
  starting: string
  invalidDefinition: string
  variablesNotObject: string
  variablesBadJson: string
}

export const instancesMessages: Record<UiLocale, InstancesMessages> = {
  en: {
    empty: 'No running processes yet.',
    emptyHint: 'Start one from a process definition.',
    title: GLOSSARY['nav.runningProcesses'].en,
    startInstance: 'Start a process',
    lastRefreshed: 'Last refreshed: {time}',
    notRefreshed: 'Not yet refreshed',
    refresh: 'Refresh',
    refreshing: 'Refreshing...',
    statusActive: 'ACTIVE',
    statusCompleted: 'COMPLETED',
    statusCancelled: 'CANCELLED',
    statusError: 'ERROR',
    definition: 'Process',
    definitionPlaceholder: 'Type a process name',
    usingActive: 'using active version {version}',
    colInstanceId: 'Process number',
    colStatus: 'Status',
    colCorrelation: 'Correlation Key',
    colStarted: 'Started',
    colUpdated: 'Last Updated',
    definitionName: 'Process name',
    activeVersion: 'Active version (auto-selected)',
    loadingVersion: 'Loading active version…',
    correlationKey: 'Correlation key (optional)',
    initialVariables: 'Initial variables (JSON object)',
    cancel: 'Cancel',
    start: 'Start',
    starting: 'Starting…',
    invalidDefinition: 'Select a valid active process name.',
    variablesNotObject: 'Initial variables must be a JSON object.',
    variablesBadJson: 'Initial variables must be valid JSON.',
  },
  ru: {
    empty: 'Запущенных процессов пока нет.',
    emptyHint: 'Запустите его из определения процесса.',
    title: GLOSSARY['nav.runningProcesses'].ru,
    startInstance: 'Запустить процесс',
    lastRefreshed: 'Обновлено: {time}',
    notRefreshed: 'Ещё не обновлялось',
    refresh: 'Обновить',
    refreshing: 'Обновление...',
    statusActive: 'АКТИВНЫЕ',
    statusCompleted: 'ЗАВЕРШЁННЫЕ',
    statusCancelled: 'ОТМЕНЁННЫЕ',
    statusError: 'С ОШИБКОЙ',
    definition: 'Процесс',
    definitionPlaceholder: 'Введите название процесса',
    usingActive: 'используется активная версия {version}',
    colInstanceId: 'Номер процесса',
    colStatus: 'Статус',
    colCorrelation: 'Ключ корреляции',
    colStarted: 'Запущен',
    colUpdated: 'Обновлён',
    definitionName: 'Название процесса',
    activeVersion: 'Активная версия (выбирается автоматически)',
    loadingVersion: 'Загрузка активной версии…',
    correlationKey: 'Ключ корреляции (необязательно)',
    initialVariables: 'Начальные переменные (объект JSON)',
    cancel: 'Отмена',
    start: 'Запустить',
    starting: 'Запуск…',
    invalidDefinition: 'Выберите действующее название активного процесса.',
    variablesNotObject: 'Начальные переменные должны быть объектом JSON.',
    variablesBadJson: 'Начальные переменные должны быть корректным JSON.',
  },
  kk: {
    empty: 'Іске қосылған процестер әзірге жоқ.',
    emptyHint: 'Оны процесс анықтамасынан іске қосыңыз.',
    title: GLOSSARY['nav.runningProcesses'].kk,
    startInstance: 'Процесті іске қосу',
    lastRefreshed: 'Соңғы жаңарту: {time}',
    notRefreshed: 'Әлі жаңартылған жоқ',
    refresh: 'Жаңарту',
    refreshing: 'Жаңартылуда...',
    statusActive: 'БЕЛСЕНДІ',
    statusCompleted: 'АЯҚТАЛҒАН',
    statusCancelled: 'БОЛДЫРМАЛҒАН',
    statusError: 'ҚАТЕМЕН',
    definition: 'Процесс',
    definitionPlaceholder: 'Процесс атауын енгізіңіз',
    usingActive: 'белсенді нұсқа қолданылады: {version}',
    colInstanceId: 'Процесс нөмірі',
    colStatus: 'Күйі',
    colCorrelation: 'Корреляция кілті',
    colStarted: 'Іске қосылды',
    colUpdated: 'Соңғы жаңартылуы',
    definitionName: 'Процесс атауы',
    activeVersion: 'Белсенді нұсқа (автоматты таңдалады)',
    loadingVersion: 'Белсенді нұсқа жүктелуде…',
    correlationKey: 'Корреляция кілті (қосымша)',
    initialVariables: 'Бастапқы айнымалылар (JSON нысаны)',
    cancel: 'Болдырмау',
    start: 'Іске қосу',
    starting: 'Іске қосылуда…',
    invalidDefinition: 'Жарамды белсенді процесс атауын таңдаңыз.',
    variablesNotObject: 'Бастапқы айнымалылар JSON нысаны болуы керек.',
    variablesBadJson: 'Бастапқы айнымалылар жарамды JSON болуы керек.',
  },
}
