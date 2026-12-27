/** Texts of four platform-operator screens (Edit tenant, Platform dashboard, Event retention, Platform migrations),
 *  per UI language (T-5203, GUI audit F31). Local on purpose: the pages have no IntlProvider. The words the platform
 *  shares (Save, Cancel, Status, Reason, Loading) come from the glossary (web/src/i18n/glossary.ts), not from here.
 *  One row per text: [en, ru, kk]. The kk texts are machine drafts until the owner's native check
 *  (docs/assets/i18n-gaps.md, section T-5203). */
import type { UiLocale } from '@/i18n/uiLocaleStore'
import { useUiLocale } from '@/i18n/uiLocaleStore'

type Row = readonly [en: string, ru: string, kk: string]

const EDIT_TENANT = {
  title: ['Edit Tenant', 'Изменение организации', 'Ұйымды өзгерту'],
  back: ['← Back to tenants', '← К списку организаций', '← Ұйымдар тізіміне'],
  invalidSlug: ['Invalid tenant slug.', 'Некорректный слаг организации.', 'Ұйымның слагы жарамсыз.'],
  slug: ['Slug', 'Слаг', 'Слаг'],
  status: ['Status', 'Статус', 'Күйі'],
  active: ['active', 'активна', 'белсенді'],
  inactive: ['inactive', 'неактивна', 'белсенсіз'],
  deactivate: ['Deactivate', 'Деактивировать', 'Белсенсіздендіру'],
  reactivate: ['Reactivate', 'Активировать снова', 'Қайта белсендендіру'],
  deactivateTitle: ['Deactivate tenant?', 'Деактивировать организацию?', 'Ұйым белсенсіздендірілсін бе?'],
  reactivateTitle: ['Reactivate tenant?', 'Активировать организацию снова?', 'Ұйым қайта белсендендірілсін бе?'],
  deactivateBody: [
    'Users of {slug} will no longer be able to sign in until it is reactivated.',
    'Пользователи {slug} не смогут входить, пока организация не будет активирована снова.',
    '{slug} пайдаланушылары ұйым қайта белсендірілгенге дейін кіре алмайды.',
  ],
  reactivateBody: [
    'Users of {slug} will be able to sign in again.',
    'Пользователи {slug} снова смогут входить.',
    '{slug} пайдаланушылары қайтадан кіре алады.',
  ],
  idpRealm: ['IDP Realm ID', 'ID realm IDP', 'IDP аймағының ID-і'],
  displayName: ['Display name', 'Название', 'Атауы'],
  hostname: ['Hostname', 'Имя хоста', 'Хост аты'],
  redirectUris: ['Redirect URIs', 'URI перенаправления', 'Қайта бағыттау URI-лері'],
  remove: ['Remove', 'Убрать', 'Алып тастау'],
  addUri: ['+ Add URI', '+ Добавить URI', '+ URI қосу'],
  saving: ['Saving…', 'Сохранение…', 'Сақталуда…'],
  saved: ['Saved', 'Сохранено', 'Сақталды'],
  noChanges: ['No changes to save.', 'Нет изменений для сохранения.', 'Сақтайтын өзгерістер жоқ.'],
  immutable: [
    'Cannot update immutable fields. Only display_name, hostname, and redirect_uris may be changed.',
    'Нельзя изменить неизменяемые поля. Можно менять только display_name, hostname и redirect_uris.',
    'Өзгертілмейтін өрістерді жаңарту мүмкін емес. Тек display_name, hostname және redirect_uris өзгертіледі.',
  ],
  idpSyncFailed: [
    'Tenant saved locally, but identity provider sync failed. Check Keycloak connectivity.',
    'Организация сохранена локально, но синхронизация с провайдером идентификации не удалась. Проверьте связь с Keycloak.',
    'Ұйым жергілікті сақталды, бірақ сәйкестендіру провайдерімен синхрондау сәтсіз аяқталды. Keycloak байланысын тексеріңіз.',
  ],
  unexpected: [
    'An unexpected error occurred. Please try again.',
    'Произошла непредвиденная ошибка. Повторите попытку.',
    'Күтпеген қате болды. Қайталап көріңіз.',
  ],
  deactivated: ['Tenant deactivated', 'Организация деактивирована', 'Ұйым белсенсіздендірілді'],
  reactivated: ['Tenant reactivated', 'Организация активирована снова', 'Ұйым қайта белсендендірілді'],
  platformNoDeactivate: [
    'The platform tenant cannot be deactivated.',
    'Организацию платформы нельзя деактивировать.',
    'Платформа ұйымын белсенсіздендіруге болмайды.',
  ],
  statusFailed: [
    'Could not change the tenant status. Please try again.',
    'Не удалось изменить статус организации. Повторите попытку.',
    'Ұйым күйін өзгерту мүмкін болмады. Қайталап көріңіз.',
  ],
} satisfies Record<string, Row>

const DASHBOARD = {
  title: ['Platform Overview', 'Обзор платформы', 'Платформаға шолу'],
  tenants: ['Tenants', 'Организации', 'Ұйымдар'],
  linksTitle: ['Platform Admin Links', 'Ссылки администратора платформы', 'Платформа әкімшісінің сілтемелері'],
  services: ['Services', 'Сервисы', 'Сервистер'],
  health: ['Health', 'Состояние системы', 'Жүйе күйі'],
  metrics: ['Metrics', 'Метрики', 'Метрикалар'],
  users: ['Users', 'Пользователи', 'Пайдаланушылар'],
} satisfies Record<string, Row>

const RETENTION = {
  title: ['Event Retention', 'Хранение событий', 'Оқиғаларды сақтау'],
  summary: ['Retention summary', 'Сводка по хранению', 'Сақтау жиынтығы'],
  loading: ['Loading…', 'Загрузка…', 'Жүктелуде…'],
  oldestMonth: ['Oldest eligible month:', 'Самый старый подходящий месяц:', 'Ең ескі жарамды ай:'],
  noneEligible: ['None currently eligible', 'Сейчас подходящих нет', 'Қазір жарамдылары жоқ'],
  protectedRecords: ['Protected records:', 'Защищённые записи:', 'Қорғалған жазбалар:'],
  tenantSchemas: [
    '{n} provisioned tenant schemas',
    'Подготовлено схем организаций: {n}',
    'Дайындалған ұйым схемалары: {n}',
  ],
  tenantSchemaOne: ['{n} provisioned tenant schema', 'Подготовлено схем организаций: {n}', 'Дайындалған ұйым схемалары: {n}'],
  computed: ['Computed {at}', 'Рассчитано {at}', 'Есептелген уақыты: {at}'],
  retire: ['Retire oldest eligible month', 'Вывести самый старый подходящий месяц', 'Ең ескі жарамды айды шығару'],
  retirement: ['Retirement', 'Вывод из хранения', 'Сақтаудан шығару'],
  started: ['Started {at}', 'Начато {at}', 'Басталды {at}'],
  completed: ['Completed {at}', 'Завершено {at}', 'Аяқталды {at}'],
  progress: [
    'Retiring… {done} of {total} tenants done',
    'Вывод… готово организаций: {done} из {total}',
    'Шығарылуда… дайын ұйымдар: {done} / {total}',
  ],
  colTenant: ['Tenant', 'Организация', 'Ұйым'],
  colOutcome: ['Outcome', 'Результат', 'Нәтиже'],
  colPartition: ['Retired partition', 'Выведенная секция', 'Шығарылған бөлім'],
  colProtected: ['Protected rows', 'Защищённые строки', 'Қорғалған жолдар'],
  colReason: ['Reason', 'Причина', 'Себебі'],
  startError: [
    'The retirement could not be started ({error}). No change was made — try again.',
    'Не удалось начать вывод ({error}). Изменений не внесено — повторите попытку.',
    'Шығаруды бастау мүмкін болмады ({error}). Өзгеріс енгізілмеді — қайталап көріңіз.',
  ],
} satisfies Record<string, Row>

const MIGRATIONS = {
  title: ['Platform Migrations', 'Миграции платформы', 'Платформа миграциялары'],
  entityType: ['Entity type', 'Тип сущности', 'Нысан түрі'],
  attribute: ['Attribute', 'Атрибут', 'Атрибут'],
  pgType: ['Column PG type', 'Тип столбца в PG', 'PG баған түрі'],
  referencesEntity: ['References entity (optional)', 'Ссылается на сущность (необязательно)', 'Сілтейтін нысан (міндетті емес)'],
  generatedAs: ['Generated-as expression (optional)', 'Вычисляемое выражение (необязательно)', 'Есептелетін өрнек (міндетті емес)'],
  start: ['Start rollout', 'Запустить развёртывание', 'Орналастыруды бастау'],
  startDifferent: ['Start a different rollout', 'Запустить другое развёртывание', 'Басқа орналастыруды бастау'],
  resume: ['Resume rollout', 'Возобновить развёртывание', 'Орналастыруды жалғастыру'],
  started: ['Started {at}', 'Начато {at}', 'Басталды {at}'],
  completed: ['Completed {at}', 'Завершено {at}', 'Аяқталды {at}'],
  colCompany: ['Company', 'Организация', 'Ұйым'],
  colOutcome: ['Outcome', 'Результат', 'Нәтиже'],
  colCompletedAt: ['Completed at', 'Завершено', 'Аяқталған уақыты'],
  colReason: ['Reason', 'Причина', 'Себебі'],
  startError: [
    'The rollout could not be started ({error}). No change was made — try again.',
    'Не удалось запустить развёртывание ({error}). Изменений не внесено — повторите попытку.',
    'Орналастыруды бастау мүмкін болмады ({error}). Өзгеріс енгізілмеді — қайталап көріңіз.',
  ],
  freshRun: [
    'Rollout started — {ok} of {total} companies now hold the change.',
    'Развёртывание запущено — изменение применено у организаций: {ok} из {total}.',
    'Орналастыру басталды — өзгеріс қолданылған ұйымдар: {ok} / {total}.',
  ],
  noOp: [
    'Every company already holds this change — nothing was applied. This was a repeat submission, not a first run.',
    'Изменение уже применено у всех организаций — ничего не сделано. Это повторная отправка, а не первый запуск.',
    'Өзгеріс барлық ұйымда бұрыннан қолданылған — ештеңе орындалмады. Бұл алғашқы іске қосу емес, қайта жіберу.',
  ],
} satisfies Record<string, Row>

type Catalogue<T extends Record<string, Row>> = Record<UiLocale, Record<keyof T, string>>

function columns<T extends Record<string, Row>>(rows: T): Catalogue<T> {
  const pick = (i: 0 | 1 | 2) => Object.fromEntries(Object.entries(rows).map(([k, v]) => [k, v[i]])) as Record<keyof T, string>
  return { en: pick(0), ru: pick(1), kk: pick(2) }
}

export const editTenantMessages = columns(EDIT_TENANT)
export const platformDashboardMessages = columns(DASHBOARD)
export const eventRetentionMessages = columns(RETENTION)
export const platformMigrationMessages = columns(MIGRATIONS)

/** Fills the {name} placeholders of a text. */
export function fillText(template: string, vars: Record<string, string | number>): string {
  return template.replace(/\{(\w+)\}/g, (_, k: string) => String(vars[k] ?? ''))
}

export const useEditTenantMessages = () => editTenantMessages[useUiLocale()]
export const usePlatformDashboardMessages = () => platformDashboardMessages[useUiLocale()]
export const useEventRetentionMessages = () => eventRetentionMessages[useUiLocale()]
export const usePlatformMigrationMessages = () => platformMigrationMessages[useUiLocale()]
