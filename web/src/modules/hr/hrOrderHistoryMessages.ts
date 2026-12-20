/** The words of the history section of the order screen (the gap analysis P-03, BP-HR-23), en/ru/kk.
 *  The file is its own so that a task of the module that adds its own words does not write into the
 *  same lines of the shared catalogue (the gap analysis `docs/bp/hr-gap-analysis.md`, section 2). It is
 *  spread into `hrMessages`, so the screen reads it from the catalogue of the module.
 *  The words of the states of an order (`created`, `executed`, `approved`, `printed`, `closed`,
 *  `cancelled`) are the ones of the register (`hr.orders.state.*`), so a state looks the same
 *  everywhere it is shown.
 *  The ru and kk texts are a machine draft: docs/design-system/language-switch.md lists them for a
 *  native check. */
const en: Record<string, string> = {
  'hr.orderHistory.title': 'History',
  'hr.orderHistory.column.event': 'What happened',
  'hr.orderHistory.column.actor': 'Who',
  'hr.orderHistory.column.at': 'When',
  'hr.orderHistory.empty': 'The order has no history yet.',
  'hr.orderHistory.truncated': 'The history is cut: it holds more facts than this page shows.',
  'hr.orderHistory.loadError': 'The history of the order could not be loaded.',
  'hr.orderHistory.retry': 'Try again',
  'hr.orderHistory.event.created': 'Created',
  'hr.orderHistory.event.changed': 'Changed',
  'hr.orderHistory.event.deleted': 'Deleted',
}

const ru: Record<string, string> = {
  'hr.orderHistory.title': 'История',
  'hr.orderHistory.column.event': 'Что произошло',
  'hr.orderHistory.column.actor': 'Кто',
  'hr.orderHistory.column.at': 'Когда',
  'hr.orderHistory.empty': 'У приказа ещё нет истории.',
  'hr.orderHistory.truncated': 'История обрезана: в ней больше фактов, чем показано на этой странице.',
  'hr.orderHistory.loadError': 'Не удалось загрузить историю приказа.',
  'hr.orderHistory.retry': 'Повторить',
  'hr.orderHistory.event.created': 'Создан',
  'hr.orderHistory.event.changed': 'Изменён',
  'hr.orderHistory.event.deleted': 'Удалён',
}

const kk: Record<string, string> = {
  'hr.orderHistory.title': 'Тарих',
  'hr.orderHistory.column.event': 'Не болды',
  'hr.orderHistory.column.actor': 'Кім',
  'hr.orderHistory.column.at': 'Қашан',
  'hr.orderHistory.empty': 'Бұйрықтың тарихы әлі жоқ.',
  'hr.orderHistory.truncated': 'Тарих қысқартылған: бұл бетте көрсетілгеннен көп оқиға бар.',
  'hr.orderHistory.loadError': 'Бұйрықтың тарихын жүктеу мүмкін болмады.',
  'hr.orderHistory.retry': 'Қайталау',
  'hr.orderHistory.event.created': 'Жасалды',
  'hr.orderHistory.event.changed': 'Өзгертілді',
  'hr.orderHistory.event.deleted': 'Жойылды',
}

export const hrOrderHistoryMessages = { en, ru, kk }
