/** tenantsMessages — the message catalogue of the Tenants screen (the platform administrator's registry of
 *  tenants), en/ru/kk.
 *
 *  SR-12 (T-4478) added the status filter and the sortable column headers to this screen; every text the screen
 *  shows lives here, so the screen follows the language of the interface. The kk texts are machine drafts until the
 *  owner's native check (the same note as navMessages.ts and the other admin catalogues).
 *
 *  T-4484 added the row action "Resend invitation / reset first administrator": its texts live here too, under
 *  `tenants.firstAdmin.*`, so the screen speaks through ONE catalogue and one provider.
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

  // ── T-4484: the row action "Resend invitation / reset first administrator" ──────────
  'tenants.firstAdmin.action': ['Resend invitation', 'Отправить приглашение', 'Шақыруды қайта жіберу'],
  'tenants.firstAdmin.dialogTitle': [
    'Resend invitation / reset first administrator',
    'Повторная отправка приглашения / сброс первого администратора',
    'Шақыруды қайта жіберу / бірінші администраторды қалпына келтіру',
  ],
  'tenants.firstAdmin.intro': [
    'A new one-time password is issued for the first administrator of this tenant. The invitation is ' +
      'mailed to the address on record; when the mail cannot be delivered the password is shown here, once.',
    'Для первого администратора этого тенанта выпускается новый одноразовый пароль. Приглашение ' +
      'отправляется на адрес, указанный в записи; если письмо доставить нельзя, пароль показывается ' +
      'здесь, один раз.',
    'Осы тұрантының бірінші администраторына жаңа бір рет қолданылатын құпия сөз шығарылады. ' +
      'Шақыру жазуда тұрған мекенжайға жіберіледі; хат жеткізілмесе, құпия сөз осында бір рет ' +
      'көрсетіледі.',
  ],
  'tenants.firstAdmin.tenant': ['Tenant', 'Тенант', 'Тұрант'],
  'tenants.firstAdmin.address': ['Administrator address', 'Адрес администратора', 'Администратор мекенжайы'],
  'tenants.firstAdmin.addressUnknown': [
    'No administrator address is on record for this tenant.',
    'Адрес администратора для этого тенанта не указан.',
    'Осы тұрант үшін администратор мекенжайы жазылмаған.',
  ],
  // The read of the address failed (a network or a permission failure): the address is not known to
  // be missing, so the confirm step does not tell the operator that the tenant has none.
  'tenants.firstAdmin.addressFailed': [
    'The administrator address could not be read.',
    'Не удалось прочитать адрес администратора.',
    'Администратор мекенжайын оқу мүмкін болмады.',
  ],
  'tenants.firstAdmin.addressLoading': [
    'Reading the administrator address...',
    'Читаем адрес администратора...',
    'Администратор мекенжайы оқылып жатыр...',
  ],
  'tenants.firstAdmin.confirm': ['Send invitation', 'Отправить приглашение', 'Шақыруды жіберу'],
  'tenants.firstAdmin.mailedTitle': ['Invitation sent', 'Приглашение отправлено', 'Шақыру жіберілді'],
  'tenants.firstAdmin.mailedBody': [
    'The invitation with the new one-time password was mailed to {address}.',
    'Приглашение с новым одноразовым паролем отправлено на {address}.',
    'Жаңа бір рет қолданылатын құпия сөзі бар шақыру {address} мекенжайына жіберілді.',
  ],
  'tenants.firstAdmin.refusedTitle': ['Invitation not sent', 'Приглашение не отправлено', 'Шақыру жіберілмеді'],
  'tenants.firstAdmin.refusedBody': [
    'The mail was refused by the outbound allow-list. Give the one-time password below to the first ' +
      'administrator of {tenant}.',
    'Письмо отклонено списком разрешённых адресов. Передайте одноразовый пароль ниже первому ' +
      'администратору {tenant}.',
    'Хат рұқсат етілген мекенжайлар тізімімен қабылданбады. Төмендегі бір рет қолданылатын құпия ' +
      'сөзді {tenant} бірінші администраторына беріңіз.',
  ],
  'tenants.firstAdmin.failedTitle': ['Invitation not sent', 'Приглашение не отправлено', 'Шақыру жіберілмеді'],
  'tenants.firstAdmin.failedBody': [
    'The mail could not be delivered. Give the one-time password below to the first administrator of {tenant}.',
    'Письмо не удалось доставить. Передайте одноразовый пароль ниже первому администратору {tenant}.',
    'Хат жеткізілмеді. Төмендегі бір рет қолданылатын құпия сөзді {tenant} бірінші ' +
      'администраторына беріңіз.',
  ],
  'tenants.firstAdmin.passwordLabel': ['One-time password', 'Одноразовый пароль', 'Бір рет қолданылатын құпия сөз'],
  'tenants.firstAdmin.passwordWarning': [
    'This password is shown once and will not be shown again. Copy it now and pass it to the administrator.',
    'Пароль показывается один раз и больше не будет показан. Скопируйте его сейчас и передайте ' +
      'администратору.',
    'Бұл құпия сөз бір рет көрсетіледі және енді көрсетілмейді. Қазір көшіріп, ' +
      'администраторға беріңіз.',
  ],
  'tenants.firstAdmin.copy': ['Copy', 'Скопировать', 'Көшіру'],
  'tenants.firstAdmin.copied': ['Copied', 'Скопировано', 'Көшірілді'],
  'tenants.firstAdmin.close': ['Close', 'Закрыть', 'Жабу'],
  'tenants.firstAdmin.error.noFirstAdmin': [
    'This tenant has no first administrator on record.',
    'У этого тенанта нет первого администратора.',
    'Осы тұрантта бірінші администратор жоқ.',
  ],
  'tenants.firstAdmin.error.notConfigured': [
    'The tenant provisioner is not configured on this deployment.',
    'Провайдер тенантов не настроен в этом развёртывании.',
    'Бұл орталықтанбада тұрант провайдері бапталмаған.',
  ],
  'tenants.firstAdmin.error.provisionerFailed': [
    'The provisioner could not issue a new one-time password.',
    'Провайдер не смог выпустить новый одноразовый пароль.',
    'Провайдер жаңа бір рет қолданылатын құпия сөз шығара алмады.',
  ],
  'tenants.firstAdmin.error.forbidden': [
    'You are not allowed to manage the first administrator of a tenant.',
    'У вас нет прав управлять первым администратором тенанта.',
    'Сізге ұйымның бірінші администраторын басқаруға құқық жоқ.',
  ],
  'tenants.firstAdmin.error.notFound': [
    'This tenant no longer exists.',
    'Этот тенант больше не существует.',
    'Бұл тұрант енді жоқ.',
  ],
  'tenants.firstAdmin.error.unknown': [
    'The action failed. Please try again.',
    'Действие не выполнено. Попробуйте ещё раз.',
    'Әрекет орындалмады. Қайта көріңіз.',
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
