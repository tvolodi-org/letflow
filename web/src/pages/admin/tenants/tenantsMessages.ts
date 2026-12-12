/** tenantsMessages — the message catalogue of the Tenants screen (the platform administrator's registry of
 *  tenants), en/ru/kk.
 *
 *  SR-12 (T-4478) added the status filter and the sortable column headers to this screen; every text the screen
 *  shows lives here, so the screen follows the language of the interface. The kk texts are machine drafts until the
 *  owner's native check (the same note as navMessages.ts and the other admin catalogues).
 *
 *  The catalogue is flat (`Record<UiLocale, Record<string, string>>`), so `catalog-completeness.test.ts` checks it
 *  for the three languages and for the Kazakh copies of Russian. */
import { createModuleIntlProvider } from '@/i18n/createModuleIntlProvider'
import type { UiLocale } from '@/i18n/uiLocaleStore'

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'tenants.title': ['Tenants', 'Организации', 'Ұйымдар'],
  'tenants.searchLabel': ['Search', 'Поиск', 'Іздеу'],
  'tenants.searchPlaceholder': ['slug or display name', 'слаг или название', 'слаг немесе атауы'],
  // The badge of a tenant of the test kind (and the suffix of its name).
  'tenants.badge.test': ['TEST', 'ТЕСТ', 'ТЕСТ'],
  'tenants.filter.status': ['Status', 'Статус', 'Күй'],
  'tenants.filter.all': ['All', 'Все', 'Барлығы'],
  'tenants.filter.active': ['Active', 'Активные', 'Белсенділер'],
  'tenants.filter.inactive': ['Inactive', 'Неактивные', 'Белсенсіздер'],
  'tenants.col.slug': ['Slug', 'Слаг', 'Слаг'],
  'tenants.col.displayName': ['Display name', 'Название', 'Атауы'],
  'tenants.col.idpRealm': ['IDP realm', 'Realm IDP', 'IDP аймағы'],
  'tenants.col.status': ['Status', 'Статус', 'Күй'],
  'tenants.col.created': ['Created', 'Создан', 'Жасалған'],
  'tenants.col.actions': ['Actions', 'Действия', 'Әрекеттер'],
  // The accessible name of a sortable header: the column and the direction the click would apply.
  'tenants.sort.by': ['Sort by {column}', 'Сортировать по: {column}', '{column} бойынша сұрыптау'],
  'tenants.sort.ascending': ['ascending', 'по возрастанию', 'өсу бойынша'],
  'tenants.sort.descending': ['descending', 'по убыванию', 'кему бойынша'],
  'tenants.status.active': ['Active', 'Активна', 'Белсенді'],
  'tenants.status.inactive': ['Inactive', 'Неактивна', 'Белсенсіз'],
  'tenants.empty': ['No tenants found.', 'Организации не найдены.', 'Ұйымдар табылмады.'],
  'tenants.add': ['+ Add Tenant', '+ Добавить организацию', '+ Ұйым қосу'],
  'tenants.action.edit': ['Edit', 'Изменить', 'Өзгерту'],
  'tenants.action.deactivate': ['Deactivate', 'Отключить', 'Белсенсіздеу'],
  'tenants.action.reactivate': ['Reactivate', 'Активировать', 'Белсендіру'],
  'tenants.action.deactivating': ['Deactivating...', 'Отключение...', 'Белсенсіздеу...'],
  'tenants.action.reactivating': ['Reactivating...', 'Активация...', 'Белсендіру...'],
  'tenants.confirm.deactivateTitle': ['Deactivate tenant?', 'Отключить организацию?', 'Ұйымды белсенсіздеу?'],
  'tenants.confirm.reactivateTitle': ['Reactivate tenant?', 'Активировать организацию?', 'Ұйымды белсендіру?'],
  'tenants.confirm.deactivateBody': [
    'This blocks normal tenant operations for {slug} until it is reactivated.',
    'Это блокирует обычную работу организации {slug}, пока она не будет активирована снова.',
    'Бұл {slug} ұйымының әдеттегі жұмысын тоқтатады, ол қайта белсендірілгенше.',
  ],
  'tenants.confirm.reactivateBody': [
    'This restores normal tenant operations for {slug}.',
    'Это восстанавливает обычную работу организации {slug}.',
    'Бұл {slug} ұйымының әдеттегі жұмысын қалпына келтіреді.',
  ],
  'tenants.confirm.cancel': ['Cancel', 'Отмена', 'Болдырмау'],
  'tenants.error.invalidSlug': [
    'Tenant identifier is invalid. Use lowercase letters, digits, and hyphens only.',
    'Идентификатор организации неверен. Только строчные буквы, цифры и дефисы.',
    'Ұйым идентификаторы қате. Тек кіші әріптер, цифрлар және сызықтар.',
  ],
  'tenants.error.invalidAction': ['Unsupported tenant lifecycle action.', 'Неподдерживаемое действие с организацией.', 'Ұйыммен әрекет түрі қолдаулы емес.'],
  'tenants.error.invalidPayload': ['This action does not accept request fields.', 'Это действие не принимает поля запроса.', 'Бұл әрекет сұрау өрістерін қабылдамайды.'],
  'tenants.error.notFound': ['This tenant no longer exists.', 'Этой организации больше нет.', 'Бұл ұйым енді жоқ.'],
  'tenants.error.inactive': [
    'This tenant is inactive. Contact a platform administrator.',
    'Организация неактивна. Обратитесь к администратору платформы.',
    'Ұйым белсенсіз. Платформа әкімшісіне хабарласыңыз.',
  ],
  'tenants.error.forbidden': [
    'You are not authorized to manage tenant lifecycle.',
    'У вас нет права управлять жизненным циклом организаций.',
    'Ұйымның өмірлік циклін басқаруға құқығыңыз жоқ.',
  ],
  'tenants.error.generic': [
    'An unexpected error occurred. Please try again.',
    'Произошла непредвиденная ошибка. Попробуйте ещё раз.',
    'Күтілмеген қате орын алды. Қайта тырысыңыз.',
  ],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const tenantsMessages: Record<UiLocale, Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}

export const TenantsIntlProvider = createModuleIntlProvider(tenantsMessages)
