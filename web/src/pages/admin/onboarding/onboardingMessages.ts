/** Texts of the onboarding screens (register, progress, result) of the platform operator, per UI language.
 *  Local on purpose: the pages have no IntlProvider. The words the platform shares (Retry) are read
 *  from the glossary (web/src/i18n/glossary.ts). One row per text: [en, ru, kk]. The kk texts are machine drafts
 *  until the owner's native check (docs/assets/i18n-gaps.md, section T-5202). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

const ROWS = {
  // ── register page
  registerTitle: ['Register Tenant', 'Регистрация организации', 'Ұйымды тіркеу'],
  submitting: ['Submitting…', 'Отправка…', 'Жіберілуде…'],
  fieldSlug: ['Slug', 'Краткое имя (slug)', 'Қысқа атау (slug)'],
  fieldDisplayName: ['Display Name', 'Отображаемое имя', 'Көрсетілетін атау'],
  fieldAdminEmail: ['Admin Email (optional)', 'E-mail администратора (необязательно)', 'Әкімшінің e-mail мекенжайы (міндетті емес)'],
  fieldHostname: ['Hostname', 'Имя хоста', 'Хост атауы'],
  fieldRealmId: ['Identity Realm ID (optional)', 'ID области идентификации (необязательно)', 'Сәйкестендіру аймағының ID-і (міндетті емес)'],
  adminEmailOptional: [
    'The administrator e-mail is optional. The tenant cannot be logged into until a realm is bound.',
    'E-mail администратора необязателен. В организацию нельзя войти, пока не привязана область идентификации.',
    'Әкімшінің e-mail мекенжайы міндетті емес. Сәйкестендіру аймағы байланыстырылмайынша, ұйымға кіру мүмкін емес.',
  ],
  adminEmailHint: [
    "Stored as a pending tenant administrator. The person becomes the active administrator at their first sign-in with this e-mail VERIFIED through the tenant's realm.",
    'Сохраняется как ожидающий администратор организации. Человек становится действующим администратором при первом входе с этим e-mail, ПОДТВЕРЖДЁННЫМ через область идентификации организации.',
    'Ұйымның күтілетін әкімшісі ретінде сақталады. Адам осы e-mail ұйымның сәйкестендіру аймағы арқылы РАСТАЛҒАН кезде, алғашқы кіруде белсенді әкімші болады.',
  ],
  realmHint: [
    'Leave empty if the realm does not exist yet; the tenant is then "not yet loginable" and the realm can be bound from the result page. The server checks the realm with the identity provider.',
    'Оставьте пустым, если области ещё нет: тогда в организацию «пока нельзя войти», а область можно привязать на странице результата. Сервер проверяет область у поставщика идентификации.',
    'Аймақ әлі жоқ болса, бос қалдырыңыз: онда ұйымға «әзірге кіру мүмкін емес», ал аймақты нәтиже бетінде байланыстыруға болады. Сервер аймақты сәйкестендіру провайдерінен тексереді.',
  ],
  infraNote: [
    'The realm and the first administrator of this tenant are created by the process; its progress and step log are shown after you register.',
    'Область и первого администратора этой организации создаёт процесс; его ход и журнал шагов показываются после регистрации.',
    'Осы ұйымның аймағы мен алғашқы әкімшісін процесс жасайды; оның барысы мен қадамдар журналы тіркеуден кейін көрсетіледі.',
  ],
  slugRequired: ['Slug is required', 'Укажите краткое имя (slug)', 'Қысқа атауды (slug) көрсетіңіз'],
  slugLength: ['Slug must be 3–63 characters', 'Краткое имя должно содержать 3–63 символа', 'Қысқа атау 3–63 таңбадан тұруы керек'],
  slugChars: [
    'Slug may only contain lowercase letters, digits, and hyphens',
    'Краткое имя может содержать только строчные буквы, цифры и дефисы',
    'Қысқа атауда тек кіші әріптер, сандар және сызықшалар болуы мүмкін',
  ],
  displayNameRequired: ['Display name is required', 'Укажите отображаемое имя', 'Көрсетілетін атауды көрсетіңіз'],
  emailInvalid: ['Enter a valid email address', 'Введите корректный адрес e-mail', 'Жарамды e-mail мекенжайын енгізіңіз'],
  realmFormat: [
    'Use 1–64 letters, digits, "_" or "-", starting with a letter or digit',
    'Используйте 1–64 букв, цифр, «_» или «-», начиная с буквы или цифры',
    '1–64 әріп, сан, «_» немесе «-» қолданыңыз, әріптен немесе саннан бастаңыз',
  ],
  hostnameRequired: ['Hostname is required', 'Укажите имя хоста', 'Хост атауын көрсетіңіз'],
  hostnameOnly: [
    'Enter a hostname only (no protocol or path)',
    'Введите только имя хоста (без протокола и пути)',
    'Тек хост атауын енгізіңіз (протоколсыз және жолсыз)',
  ],
  realmServerFormat: [
    'The server rejected this realm id: invalid format.',
    'Сервер отклонил этот ID области: неверный формат.',
    'Сервер бұл аймақ ID-ін қабылдамады: пішімі қате.',
  ],
  realmServerReserved: [
    'The server rejected this realm id: it is reserved.',
    'Сервер отклонил этот ID области: он зарезервирован.',
    'Сервер бұл аймақ ID-ін қабылдамады: ол резервтелген.',
  ],
  realmNotFound: [
    'The identity provider does not know this realm.',
    'Поставщик идентификации не знает такой области.',
    'Сәйкестендіру провайдері мұндай аймақты білмейді.',
  ],
  realmNotBlank: ['The realm id must not be blank.', 'ID области не должен быть пустым.', 'Аймақ ID-і бос болмауы керек.'],
  realmRejected: ['The server rejected this realm id.', 'Сервер отклонил этот ID области.', 'Сервер бұл аймақ ID-ін қабылдамады.'],
  adminEmailRejected: ['The server rejected the admin email.', 'Сервер отклонил e-mail администратора.', 'Сервер әкімшінің e-mail мекенжайын қабылдамады.'],
  conflict: [
    'A conflict was detected. Please check your inputs.',
    'Обнаружен конфликт. Проверьте введённые данные.',
    'Қайшылық анықталды. Енгізілген деректерді тексеріңіз.',
  ],
  serverValidation: [
    'The server rejected the submission due to a validation error. Please check all fields.',
    'Сервер отклонил отправку из-за ошибки проверки. Проверьте все поля.',
    'Сервер тексеру қатесіне байланысты жіберуді қабылдамады. Барлық өрістерді тексеріңіз.',
  ],
  idpFailed: [
    'Tenant provisioning failed at the identity provider. Check Keycloak connectivity and try again.',
    'Создание организации не удалось на стороне поставщика идентификации. Проверьте связь с Keycloak и повторите.',
    'Ұйымды құру сәйкестендіру провайдері тарапында сәтсіз аяқталды. Keycloak байланысын тексеріп, қайталаңыз.',
  ],
  serviceUnavailable: [
    'The onboarding service is temporarily unavailable. Please try again in a moment.',
    'Сервис подключения организаций временно недоступен. Повторите чуть позже.',
    'Ұйымдарды қосу сервисі уақытша қолжетімсіз. Біраздан кейін қайталаңыз.',
  ],
  unexpected: [
    'An unexpected error occurred. Please try again.',
    'Произошла непредвиденная ошибка. Повторите попытку.',
    'Күтпеген қате орын алды. Әрекетті қайталаңыз.',
  ],
  // ── progress page
  progressTitle: ['Onboarding in Progress', 'Подключение организации выполняется', 'Ұйымды қосу орындалуда'],
  progressLabel: ['Onboarding in progress', 'Подключение организации выполняется', 'Ұйымды қосу орындалуда'],
  progressSetup: [
    'Setting up tenant — this may take a moment…',
    'Настройка организации — это может занять некоторое время…',
    'Ұйым бапталуда — бұл біраз уақыт алуы мүмкін…',
  ],
  onboardingId: ['Onboarding ID:', 'ID подключения:', 'Қосу ID-і:'],
  statusUnavailable: [
    'Unable to check onboarding status. The service may be temporarily unavailable.',
    'Не удалось проверить статус подключения. Сервис может быть временно недоступен.',
    'Қосу күйін тексеру мүмкін болмады. Сервис уақытша қолжетімсіз болуы мүмкін.',
  ],
  // ── result page
  restoring: ['Restoring onboarding state…', 'Восстановление состояния подключения…', 'Қосу күйі қалпына келтірілуде…'],
  restoreFailedTitle: ['Could not restore onboarding state', 'Не удалось восстановить состояние подключения', 'Қосу күйін қалпына келтіру мүмкін болмады'],
  restoreFailedText: [
    'The onboarding record for this page could not be retrieved. The URL may be invalid.',
    'Не удалось получить запись подключения для этой страницы. Возможно, адрес неверный.',
    'Осы беттің қосу жазбасын алу мүмкін болмады. Мекенжай қате болуы мүмкін.',
  ],
  startOver: ['Start over', 'Начать заново', 'Қайта бастау'],
  adminNone: ['No administrator set up', 'Администратор не настроен', 'Әкімші бапталмаған'],
  adminPending: [
    'Administrator pending: becomes active at first sign-in',
    'Администратор ожидается: станет действующим при первом входе',
    'Әкімші күтілуде: алғашқы кіруде белсенді болады',
  ],
  adminNotStored: ['Administrator NOT stored', 'Администратор НЕ сохранён', 'Әкімші САҚТАЛМАДЫ'],
  adminNotProvisioned: ['Administrator details not used', 'Данные администратора не использованы', 'Әкімші деректері қолданылмады'],
  adminUnknown: ['Administrator status unknown', 'Статус администратора неизвестен', 'Әкімші күйі белгісіз'],
  bindNotFound: ['This onboarding record was not found.', 'Запись подключения не найдена.', 'Қосу жазбасы табылмады.'],
  bindConflict: [
    'The realm could not be bound (conflict).',
    'Не удалось привязать область (конфликт).',
    'Аймақты байланыстыру мүмкін болмады (қайшылық).',
  ],
  bindReserved: ['This realm id is reserved.', 'Этот ID области зарезервирован.', 'Бұл аймақ ID-і резервтелген.'],
  bindFormat: ['The realm id has an invalid format.', 'ID области имеет неверный формат.', 'Аймақ ID-інің пішімі қате.'],
  bindRejected: ['The realm id was rejected.', 'ID области отклонён.', 'Аймақ ID-і қабылданбады.'],
  bindUnreachable: [
    'The identity provider could not be reached. Try again in a moment.',
    'Не удалось связаться с поставщиком идентификации. Повторите чуть позже.',
    'Сәйкестендіру провайдеріне қосылу мүмкін болмады. Біраздан кейін қайталаңыз.',
  ],
  tenantReady: ['Tenant created and ready to log into.', 'Организация создана, в неё можно войти.', 'Ұйым құрылды, оған кіруге болады.'],
  tenantNotLoginable: [
    'Tenant created, but not yet loginable: no identity realm is bound.',
    'Организация создана, но войти пока нельзя: область идентификации не привязана.',
    'Ұйым құрылды, бірақ әзірге кіру мүмкін емес: сәйкестендіру аймағы байланыстырылмаған.',
  ],
  rowLogin: ['Login', 'Вход', 'Кіру'],
  realmBound: ['Realm bound:', 'Область привязана:', 'Аймақ байланыстырылған:'],
  notLoginable: ['Not yet loginable', 'Войти пока нельзя', 'Әзірге кіру мүмкін емес'],
  nextStepsLabel: ['Login next steps', 'Дальнейшие шаги для входа', 'Кіруге арналған келесі қадамдар'],
  nextStepsTitle: [
    'Next steps to make this tenant loginable',
    'Что сделать, чтобы в организацию можно было войти',
    'Ұйымға кіруді мүмкін ету үшін не істеу керек',
  ],
  administrator: ['Administrator', 'Администратор', 'Әкімші'],
  grantId: ['Grant ID:', 'ID назначения:', 'Тағайындау ID-і:'],
  notUsedDetails: ['Details you entered that were not used:', 'Введённые данные, которые не были использованы:', 'Енгізілген, бірақ қолданылмаған деректер:'],
  ignoredLabel: ['Ignored fields', 'Пропущенные поля', 'Еленбеген өрістер'],
  ignoredTitle: ['Fields not used by the server', 'Поля, не использованные сервером', 'Сервер қолданбаған өрістер'],
  ignoredText: [
    'The following request fields were received but not used:',
    'Следующие поля запроса были получены, но не использованы:',
    'Сұраныстың мына өрістері алынды, бірақ қолданылмады:',
  ],
  bindLabel: ['Bind realm', 'Привязать область', 'Аймақты байланыстыру'],
  bindTitle: ['Bind an identity realm', 'Привязка области идентификации', 'Сәйкестендіру аймағын байланыстыру'],
  bindText: [
    'Once the realm exists, bind it here. A realm can be bound once and cannot be changed afterwards. The server checks the realm with the identity provider.',
    'Когда область появится, привяжите её здесь. Область можно привязать один раз, позже её нельзя изменить. Сервер проверяет область у поставщика идентификации.',
    'Аймақ пайда болған соң, оны осында байланыстырыңыз. Аймақты бір рет байланыстыруға болады, кейін өзгерту мүмкін емес. Сервер аймақты сәйкестендіру провайдерінен тексереді.',
  ],
  realmIdLabel: ['Realm ID', 'ID области', 'Аймақ ID-і'],
  openWorkspace: ['Open {slug} workspace', 'Открыть рабочее место {slug}', '{slug} жұмыс орнын ашу'],
  backToAdmin: ['Back to Admin', 'Назад к администрированию', 'Әкімшілікке оралу'],
} as const

export type OnboardingMessages = Record<keyof typeof ROWS, string>

function column(i: 0 | 1 | 2): OnboardingMessages {
  return Object.fromEntries(Object.entries(ROWS).map(([k, v]) => [k, v[i]])) as OnboardingMessages
}

export const onboardingMessages: Record<UiLocale, OnboardingMessages> = { en: column(0), ru: column(1), kk: column(2) }

/** Fills the {slug} placeholder of a text. */
export function fillOnboarding(template: string, vars: Record<string, string>): string {
  return template.replace(/\{(\w+)\}/g, (_, k: string) => vars[k] ?? '')
}
