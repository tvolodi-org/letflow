/** approvalRoutesMessages — BP-PLATFORM-39 part C. Message catalog of the Approval routes admin screen, en/ru/kk.
 *  The ru/kk wording is a machine draft: a native speaker checks it (same note as navMessages.ts). */
export const APPROVAL_ROUTES_UI_LOCALES = ['en', 'ru', 'kk'] as const
export type ApprovalRoutesUiLocale = (typeof APPROVAL_ROUTES_UI_LOCALES)[number]

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'approvalRoutes.eyebrow': ['Tenant administration', 'Администрирование организации', 'Ұйымды әкімшілендіру'],
  'approvalRoutes.title': ['Approval routes', 'Маршруты утверждения', 'Бекіту маршруттары'],
  'approvalRoutes.lede': [
    'Choose who approves the documents of each module, and how many people must approve.',
    'Выберите, кто утверждает документы каждого модуля и сколько человек должны утвердить.',
    'Әр модульдің құжаттарын кім бекітетінін және неше адам бекітуі тиіс екенін таңдаңыз.',
  ],
  'approvalRoutes.list.label': ['Modules', 'Модули', 'Модульдер'],
  'approvalRoutes.col.module': ['Module', 'Модуль', 'Бөлім'],
  'approvalRoutes.col.route': ['Route', 'Маршрут', 'Бекіту маршруты'],
  'approvalRoutes.col.who': ['Who approves', 'Кто утверждает', 'Кім бекітеді'],
  'approvalRoutes.loading': ['Loading approval routes', 'Загрузка маршрутов утверждения', 'Бекіту маршруттары жүктелуде'],
  'approvalRoutes.retry': ['Try again', 'Повторить', 'Қайталау'],
  'approvalRoutes.pill.on': ['Route', 'Маршрут', 'Маршрут бар'],
  'approvalRoutes.pill.off': ['No route', 'Нет маршрута', 'Маршрут жоқ'],
  'approvalRoutes.empty': ['No module is installed', 'Не установлен ни один модуль', 'Ешбір модуль орнатылмаған'],
  'approvalRoutes.emptyText': [
    'Approval routes are set per module. Install a module that has documents (for example Stock or Assets) and it appears here.',
    'Маршруты утверждения задаются для каждого модуля. Установите модуль с документами (например, Запасы или Активы), и он появится здесь.',
    'Бекіту маршруттары әр модуль үшін беріледі. Құжаттары бар модульді (мысалы, Қорлар немесе Активтер) орнатыңыз, ол осында пайда болады.',
  ],
  'approvalRoutes.pick': ['Pick a module to see and change its route.', 'Выберите модуль, чтобы увидеть и изменить его маршрут.', 'Маршрутты көру және өзгерту үшін модульді таңдаңыз.'],
  'approvalRoutes.close': ['Close', 'Закрыть', 'Жабу'],
  'approvalRoutes.summary.none': ["Today's behaviour", 'Как сейчас', 'Қазіргідей'],
  'approvalRoutes.summary.role': ['Role {role}, {n} to approve', 'Роль {role}, утверждают: {n}', 'Рөл {role}, бекітеді: {n}'],
  'approvalRoutes.summary.user': ['A named person', 'Назначенный человек', 'Белгіленген адам'],
  'approvalRoutes.summary.stages': ['{n} stages', 'Этапов: {n}', 'Кезеңдер: {n}'],
  'approvalRoutes.summary.notInstalled': ['(module not installed)', '(модуль не установлен)', '(модуль орнатылмаған)'],
  'approvalRoutes.detail.module': ['Module', 'Модуль', 'Модуль бөлімі'],
  'approvalRoutes.detail.route': ['Route', 'Маршрут', 'Маршрут сипаттамасы'],
  'approvalRoutes.detail.lastChange': ['Last change', 'Последнее изменение', 'Соңғы өзгеріс'],
  'approvalRoutes.change.never': ['Never changed', 'Не менялось', 'Өзгертілмеген'],
  'approvalRoutes.change.by': ['{name}, {when}', '{name}, {when}', '{name}, {when}'],
  'approvalRoutes.change.unknownUser': ['Unknown user', 'Неизвестный пользователь', 'Белгісіз пайдаланушы'],
  'approvalRoutes.none': [
    "No route: today's behaviour. Documents of this module are approved as the process is drawn.",
    'Нет маршрута: всё как сейчас. Документы этого модуля утверждаются так, как нарисован процесс.',
    'Маршрут жоқ: қазіргідей. Бұл модульдің құжаттары процесс сызылғандай бекітіледі.',
  ],
  'approvalRoutes.orphan': [
    'This module is not installed any more. Its route is kept but cannot be changed here.',
    'Этот модуль больше не установлен. Маршрут сохранён, но здесь его изменить нельзя.',
    'Бұл модуль енді орнатылмаған. Маршрут сақталған, бірақ мұнда өзгертуге болмайды.',
  ],
  'approvalRoutes.multi': [
    'This route has {n} stages. This screen edits a route of one stage; the editor of several stages comes with the next slice. A route of several stages is not run yet: an approval of this module stops with an error until it is reduced to one stage or removed.',
    'В этом маршруте этапов: {n}. Здесь редактируется маршрут из одного этапа; редактор нескольких этапов появится в следующем срезе. Маршрут из нескольких этапов пока не выполняется: утверждение в этом модуле останавливается с ошибкой, пока маршрут не сведён к одному этапу или не удалён.',
    'Бұл маршрутта кезеңдер: {n}. Мұнда бір кезеңді маршрут өңделеді; бірнеше кезеңнің редакторы келесі бөлікте шығады. Бірнеше кезеңді маршрут әлі орындалмайды: маршрут бір кезеңге дейін қысқартылғанша немесе жойылғанша, осы модульдегі бекіту қатемен тоқтайды.',
  ],
  'approvalRoutes.stage': ['Stage {k}: {who}', 'Этап {k}: {who}', 'Кезең {k}: {who}'],
  'approvalRoutes.enabled.label': ['Documents of this module are approved by a route', 'Документы этого модуля утверждаются по маршруту', 'Бұл модульдің құжаттары маршрут бойынша бекітіледі'],
  'approvalRoutes.kind.label': ['Who approves', 'Кто утверждает', 'Кім бекітеді'],
  'approvalRoutes.kind.role': ['A role', 'Роль', 'Рөл'],
  'approvalRoutes.kind.user': ['A named person', 'Назначенный человек', 'Белгіленген адам'],
  'approvalRoutes.role.label': ['Role', 'Роль', 'Рөл'],
  'approvalRoutes.role.pick': ['Pick a role', 'Выберите роль', 'Рөлді таңдаңыз'],
  'approvalRoutes.role.notFound': ['{name} (not found)', '{name} (не найдена)', '{name} (табылмады)'],
  'approvalRoutes.role.text.hint': [
    "The role list could not be loaded; type the role's exact name.",
    'Список ролей не загрузился; введите точное название роли.',
    'Рөлдер тізімі жүктелмеді; рөлдің нақты атауын енгізіңіз.',
  ],
  'approvalRoutes.person.label': ['Person', 'Человек', 'Адам'],
  'approvalRoutes.person.hint': ['Type at least 2 letters of the name', 'Введите не менее 2 букв имени', 'Атының кемінде 2 әрпін енгізіңіз'],
  'approvalRoutes.person.none': ['No one found', 'Никого не найдено', 'Ешкім табылмады'],
  'approvalRoutes.person.more': ['Showing the first 10; type more letters to narrow', 'Показаны первые 10; введите больше букв, чтобы сузить', 'Алғашқы 10 көрсетілген; тарылту үшін көбірек әріп енгізіңіз'],
  'approvalRoutes.person.unavailable': ['The person search is not available', 'Поиск человека недоступен', 'Адамды іздеу қолжетімсіз'],
  'approvalRoutes.person.chosen': ['Chosen: {name}', 'Выбран: {name}', 'Таңдалған: {name}'],
  'approvalRoutes.person.gone': ['A person who is no longer active in the company', 'Человек, который больше не работает в компании', 'Компанияда енді белсенді емес адам'],
  'approvalRoutes.person.change': ['Change', 'Изменить', 'Өзгерту'],
  'approvalRoutes.howMany.label': ['How many must approve', 'Сколько человек должны утвердить', 'Неше адам бекітуі тиіс'],
  'approvalRoutes.howMany.hintRole': ['Different people who hold the role; each counts once.', 'Разные люди с этой ролью; каждый считается один раз.', 'Осы рөлі бар әртүрлі адамдар; әрқайсысы бір рет есептеледі.'],
  'approvalRoutes.howMany.hintUser': ['A named person approves once.', 'Назначенный человек утверждает один раз.', 'Белгіленген адам бір рет бекітеді.'],
  'approvalRoutes.oneAction.label': ['The person who did it may also approve, in one action', 'Тот, кто оформил, может сразу и утвердить, одним действием', 'Ресімдеген адам бір әрекетпен бірден бекіте алады'],
  'approvalRoutes.oneAction.hint': ['Both facts are logged: who did it and who approved.', 'Записываются оба факта: кто оформил и кто утвердил.', 'Екі факт те жазылады: кім ресімдеді және кім бекітті.'],
  'approvalRoutes.reason.label': ['Reason', 'Причина', 'Себебі'],
  'approvalRoutes.reason.hint': ['Required. It is kept in the audit log.', 'Обязательно. Сохраняется в журнале аудита.', 'Міндетті. Аудит журналында сақталады.'],
  'approvalRoutes.missing.role': ['Pick a role', 'Выберите роль', 'Рөлді таңдаңыз'],
  'approvalRoutes.missing.user': ['Pick a person', 'Выберите человека', 'Адамды таңдаңыз'],
  'approvalRoutes.missing.howMany': ['How many: a whole number from 1 to 20', 'Сколько: целое число от 1 до 20', 'Неше: 1-ден 20-ға дейінгі бүтін сан'],
  'approvalRoutes.missing.reason': ['Write a reason', 'Укажите причину', 'Себебін жазыңыз'],
  'approvalRoutes.save': ['Save', 'Сохранить', 'Сақтау'],
  'approvalRoutes.cancel': ['Cancel', 'Отмена', 'Бас тарту'],
  'approvalRoutes.toast.saved': ['Approval route saved', 'Маршрут утверждения сохранён', 'Бекіту маршруты сақталды'],
  'approvalRoutes.error.not_enough_holders': [
    'Fewer people hold this role than the number you asked for. A role nobody holds cannot approve. Lower the number or give the role to more people.',
    'Людей с этой ролью меньше, чем вы запросили. Роль, которой ни у кого нет, не может утверждать. Уменьшите число или выдайте роль большему числу людей.',
    'Бұл рөлі бар адамдар сіз сұраған санынан аз. Ешкімде жоқ рөл бекіте алмайды. Санды азайтыңыз немесе рөлді көбірек адамға беріңіз.',
  ],
  'approvalRoutes.error.unknown_role': [
    'This role does not exist in your company. Pick a role from the list.',
    'Такой роли нет в вашей компании. Выберите роль из списка.',
    'Мұндай рөл компанияңызда жоқ. Тізімнен рөлді таңдаңыз.',
  ],
  'approvalRoutes.error.unknown_user': [
    'This person is not an active user of your company. Pick another person.',
    'Этот человек не является активным пользователем вашей компании. Выберите другого.',
    'Бұл адам компанияңыздың белсенді пайдаланушысы емес. Басқасын таңдаңыз.',
  ],
  'approvalRoutes.error.invalid_how_many': [
    'How many: a whole number from 1 to 20; a named person approves once.',
    'Сколько: целое число от 1 до 20; назначенный человек утверждает один раз.',
    'Неше: 1-ден 20-ға дейінгі бүтін сан; белгіленген адам бір рет бекітеді.',
  ],
  'approvalRoutes.error.invalid_reason': [
    'Write a reason (it is kept in the audit log).',
    'Укажите причину (она сохраняется в журнале аудита).',
    'Себебін жазыңыз (ол аудит журналында сақталады).',
  ],
  'approvalRoutes.error.unknown_module': [
    'This module is not installed any more; its route cannot be changed.',
    'Этот модуль больше не установлен; его маршрут изменить нельзя.',
    'Бұл модуль енді орнатылмаған; оның маршрутын өзгертуге болмайды.',
  ],
  'approvalRoutes.error.shape': [
    'The route could not be saved: the server refused its shape. Reload the page and try again.',
    'Маршрут не сохранён: сервер отклонил его форму. Обновите страницу и повторите.',
    'Маршрут сақталмады: сервер оның пішімін қабылдамады. Бетті жаңартып, қайталаңыз.',
  ],
  'approvalRoutes.error.forbidden': [
    'You do not have the permission to change approval routes (Approval routes management).',
    'У вас нет права менять маршруты утверждения (управление маршрутами утверждения).',
    'Бекіту маршруттарын өзгертуге рұқсатыңыз жоқ (бекіту маршруттарын басқару).',
  ],
  'approvalRoutes.error.concurrent_change': [
    'Someone changed this route at the same time. The screen shows the current route now; make your change again.',
    'Кто-то изменил этот маршрут одновременно. Экран показывает текущий маршрут; повторите изменение.',
    'Біреу бұл маршрутты бір мезгілде өзгертті. Экран ағымдағы маршрутты көрсетеді; өзгерісті қайталаңыз.',
  ],
  'approvalRoutes.error.generic': ['The route could not be saved. Try again.', 'Не удалось сохранить маршрут. Повторите попытку.', 'Маршрутты сақтау мүмкін болмады. Қайталап көріңіз.'],
  'approvalRoutes.module.stock': ['Stock', 'Запасы', 'Қорлар'],
  'approvalRoutes.module.assets': ['Assets', 'Активы', 'Активтер'],
  'approvalRoutes.module.catalog_items': ['Catalog items', 'Номенклатура', 'Номенклатура тізімі'],
  'approvalRoutes.module.codes': ['Codes', 'Коды', 'Кодтар'],
  'approvalRoutes.module.locations': ['Locations', 'Места хранения', 'Орналасу орындары'],
  'approvalRoutes.module.org': ['Organization', 'Организация', 'Ұйым'],
  'approvalRoutes.module.procurement': ['Procurement', 'Закупки', 'Сатып алу'],
  'approvalRoutes.module.exam': ['Exams', 'Экзамены', 'Емтихандар'],
  'approvalRoutes.module.maintenance': ['Maintenance', 'Обслуживание', 'Қызмет көрсету'],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const approvalRoutesMessages: Record<ApprovalRoutesUiLocale, Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}
