/** Texts of the Services page (platform operator), per UI language. Local on purpose: the page has no IntlProvider.
 *  The words the platform shares (Save, Cancel, Delete, Version) are NOT here: the page reads them from the
 *  glossary (web/src/i18n/glossary.ts). One row per text: [en, ru, kk]. The kk texts are machine drafts until the
 *  owner's native check (docs/assets/i18n-gaps.md, section T-5202). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

const ROWS = {
  title: ['Services', 'Сервисы', 'Сервистер'],
  registerButton: ['+ Register service', '+ Зарегистрировать сервис', '+ Сервисті тіркеу'],
  searchPlaceholder: ['service ID or endpoint', 'ID сервиса или адрес', 'Сервис ID немесе мекенжай'],
  scopeAll: ['All', 'Все', 'Барлығы'],
  scopeGlobal: ['Global', 'Глобальный', 'Жаһандық'],
  scopeTenant: ['Tenant-scoped', 'Для одной организации', 'Бір ұйымға арналған'],
  empty: ['No services found.', 'Сервисы не найдены.', 'Сервистер табылмады.'],
  colServiceId: ['Service ID', 'ID сервиса', 'Сервис ID'],
  colScope: ['Scope', 'Область', 'Аумақ'],
  colEndpoint: ['Endpoint', 'Адрес', 'Мекенжай'],
  colAuth: ['Auth', 'Аутентификация', 'Аутентификациялау'],
  colTimeout: ['Timeout (ms)', 'Тайм-аут (мс)', 'Күту уақыты (мс)'],
  colRetries: ['Retries', 'Повторы', 'Қайталаулар'],
  colOwnerTenant: ['Owner tenant', 'Организация-владелец', 'Иесі ұйым'],
  colActions: ['Actions', 'Действия', 'Әрекеттер'],
  editScope: ['Edit scope', 'Изменить область', 'Аумақты өзгерту'],
  publishNew: ['Publish new version', 'Опубликовать новую версию', 'Жаңа нұсқаны жариялау'],
  retire: ['Retire', 'Вывести из обращения', 'Айналымнан шығару'],
  registerTitle: ['Register service', 'Регистрация сервиса', 'Сервисті тіркеу'],
  fieldScope: ['Scope', 'Область', 'Аумақ'],
  scopeGlobalAll: ['Global (all tenants)', 'Глобальный (все организации)', 'Жаһандық (барлық ұйымдар)'],
  fieldOwnerTenantId: ['Owner tenant ID', 'ID организации-владельца', 'Иесі ұйымның ID-і'],
  fieldAuthMethod: ['Auth method', 'Способ аутентификации', 'Аутентификация тәсілі'],
  authNone: ['None', 'Нет', 'Жоқ'],
  authApiKey: ['API Key', 'API-ключ', 'API кілті'],
  authMutualTls: ['Mutual TLS', 'Взаимный TLS', 'Өзара TLS'],
  fieldEndpointUrl: ['Endpoint URL', 'URL адреса', 'Мекенжай URL'],
  fieldTimeout: ['Timeout (ms)', 'Тайм-аут (мс)', 'Күту уақыты (мс)'],
  fieldMaxRetries: ['Max retries', 'Макс. число повторов', 'Қайталаудың ең көп саны'],
  fieldRequestSchema: ['Request schema', 'Схема запроса', 'Сұраныс схемасы'],
  fieldResponseSchema: ['Response schema', 'Схема ответа', 'Жауап схемасы'],
  fieldRetryPolicy: ['Retry policy', 'Политика повторов', 'Қайталау саясаты'],
  registerFailed: ['Failed to register service.', 'Не удалось зарегистрировать сервис.', 'Сервисті тіркеу мүмкін болмады.'],
  register: ['Register', 'Зарегистрировать', 'Тіркеу'],
  registering: ['Registering…', 'Регистрация…', 'Тіркелуде…'],
  editScopeTitle: ['Edit scope — {id}', 'Изменение области — {id}', 'Аумақты өзгерту — {id}'],
  updateFailed: ['Failed to update scope.', 'Не удалось изменить область.', 'Аумақты өзгерту мүмкін болмады.'],
  saving: ['Saving…', 'Сохранение…', 'Сақталуда…'],
  removeTitle: ['Remove service?', 'Удалить сервис?', 'Сервис жойылсын ба?'],
  removeText: [
    'Active definitions referencing {id} will be listed. This cannot be undone.',
    'Будут показаны активные определения, ссылающиеся на {id}. Это действие нельзя отменить.',
    '{id} сервисіне сілтейтін белсенді анықтамалар көрсетіледі. Бұл әрекетті болдырмау мүмкін емес.',
  ],
  deleteFailed: [
    'Failed to delete service. It may be referenced by active definitions.',
    'Не удалось удалить сервис. На него могут ссылаться активные определения.',
    'Сервисті жою мүмкін болмады. Оған белсенді анықтамалар сілтеуі мүмкін.',
  ],
  deleting: ['Deleting…', 'Удаление…', 'Жойылуда…'],
  publishTitle: ['Publish new version — {id}', 'Публикация новой версии — {id}', 'Жаңа нұсқаны жариялау — {id}'],
  publish: ['Publish', 'Опубликовать', 'Жариялау'],
  publishing: ['Publishing…', 'Публикация…', 'Жариялануда…'],
  publish409: [
    'Version already exists for this service.',
    'Такая версия этого сервиса уже существует.',
    'Бұл сервистің мұндай нұсқасы бұрыннан бар.',
  ],
  publish422: [
    'Validation failed — check the required fields.',
    'Проверка не пройдена — проверьте обязательные поля.',
    'Тексеру өтпеді — міндетті өрістерді тексеріңіз.',
  ],
  publishFailed: ['Failed to publish version.', 'Не удалось опубликовать версию.', 'Нұсқаны жариялау мүмкін болмады.'],
  retireTitle: ['Retire service version?', 'Вывести версию сервиса из обращения?', 'Сервис нұсқасы айналымнан шығарылсын ба?'],
  retireText: [
    "This retires {id}'s current version. Processes already using it will keep running unaffected; new processes will no longer be able to choose it.",
    'Текущая версия сервиса {id} будет выведена из обращения. Уже запущенные процессы продолжат работу без изменений; новые процессы больше не смогут её выбрать.',
    '{id} сервисінің ағымдағы нұсқасы айналымнан шығарылады. Іске қосылған процестер өзгеріссіз жұмысын жалғастырады; жаңа процестер оны таңдай алмайды.',
  ],
  retire409: ['This version is already retired.', 'Эта версия уже выведена из обращения.', 'Бұл нұсқа айналымнан бұрын шығарылған.'],
  // T-5434: the row of a retired SERVICE is locked with its own word: the row is a service, not
  // a version, so the 409 text of the retire route ("This version is already retired") is wrong here.
  retiredLocked: ['This service is already retired.', 'Этот сервис уже выведен из обращения.', 'Бұл сервис айналымнан бұрын шығарылған.'],
  retireFailed: ['Failed to retire service.', 'Не удалось вывести сервис из обращения.', 'Сервисті айналымнан шығару мүмкін болмады.'],
  retiring: ['Retiring…', 'Вывод из обращения…', 'Айналымнан шығарылуда…'],
} as const

export type ServicesMessages = Record<keyof typeof ROWS, string>

function column(i: 0 | 1 | 2): ServicesMessages {
  return Object.fromEntries(Object.entries(ROWS).map(([k, v]) => [k, v[i]])) as ServicesMessages
}

export const servicesMessages: Record<UiLocale, ServicesMessages> = { en: column(0), ru: column(1), kk: column(2) }

/** Fills the {id} (or other {name}) placeholders of a text. */
export function fillServices(template: string, vars: Record<string, string>): string {
  return template.replace(/\{(\w+)\}/g, (_, k: string) => vars[k] ?? '')
}
