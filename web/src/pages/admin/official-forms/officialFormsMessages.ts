/** officialFormsMessages — T-1983. Message catalog of the Official forms admin screen, en/ru/kk.
 *  The form codes and names live in the folder of the module that ships the form and follow
 *  priv/print_forms/messages.json (`<form>.form_code`, `<form>.title`).
 *  The ru/kk wording of the screen text is a machine draft: a native speaker checks it (same note as navMessages.ts). */
import { getModulesWithPrintForms } from '@/modules/registry'

export const OFFICIAL_FORMS_UI_LOCALES = ['en', 'ru', 'kk'] as const
export type OfficialFormsUiLocale = (typeof OFFICIAL_FORMS_UI_LOCALES)[number]

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'officialForms.eyebrow': ['Company administration', 'Администрирование организации', 'Ұйымды әкімшілендіру'],
  'officialForms.title': ['Official forms', 'Официальные формы', 'Ресми нысандар'],
  'officialForms.lede': [
    'Replace an official form with your own Word template; put field names where the values go.',
    'Замените официальную форму своим шаблоном Word: имена полей ставьте там, где должны быть значения.',
    'Ресми нысанды өз Word үлгіңізбен ауыстырыңыз: өріс атауларын мәндер тұратын жерге қойыңыз.',
  ],
  'officialForms.notice.printsPending': [
    "A form with your company's own active template prints as Word (.docx) only, in the language of that template. Other forms also print as PDF, in the standard layout.",
    'Форма, для которой действует шаблон вашей организации, печатается только в Word (.docx) на языке этого шаблона. Остальные формы печатаются и в PDF по стандартной форме.',
    'Ұйымыңыздың белсенді үлгісі бар нысан сол үлгі тілінде тек Word (.docx) түрінде басылады. Қалған нысандар стандартты түрде PDF болып та басылады.',
  ],
  // A form shipped as a Word file (T-5358): it has no PDF, so the banner of the other forms is not true for it.
  'officialForms.notice.wordOnly': [
    'This form prints as Word (.docx) only.',
    'Эта форма печатается только в Word (.docx).',
    'Бұл нысан тек Word (.docx) түрінде басылады.',
  ],
  // The forms the platform prints itself (T-4415, the month sheet): the print reads the KZ default
  // layout and not an own copy of the template, so the screen says that instead of the banner above.
  'officialForms.notice.platformRenderedShort': [
    'This form is printed by the platform itself.',
    'Эту форму печатает сама платформа.',
    'Бұл нысанды платформа өзі басады.',
  ],
  'officialForms.notice.platformRendered': [
    'The platform prints this form in the standard layout. A company template is not used for it yet.',
    'Платформа печатает эту форму по стандартной форме. Свой шаблон для неё пока не используется.',
    'Платформа бұл нысанды стандартты түрде басады. Оның үшін өз үлгісі әлі қолданылмайды.',
  ],
  'officialForms.list.label': ['Official forms', 'Официальные формы', 'Ресми нысандар'],
  'officialForms.col.form': ['Form', 'Форма', 'Нысан'],
  'officialForms.col.module': ['Module', 'Модуль', 'Модуль'],
  'officialForms.col.state': ['Template', 'Шаблон', 'Үлгі'],
  'officialForms.loading': ['Loading official forms', 'Загрузка официальных форм', 'Ресми нысандар жүктелуде'],
  'officialForms.retry': ['Try again', 'Повторить', 'Қайталау'],
  'officialForms.pick': ['Pick a form to see its templates.', 'Выберите форму, чтобы увидеть её шаблоны.', 'Үлгілерін көру үшін нысанды таңдаңыз.'],
  'officialForms.close': ['Close', 'Закрыть', 'Жабу'],
  'officialForms.state.standard': ['Standard', 'Стандартная', 'Стандартты'],
  'officialForms.state.own': ['Own template {versions}', 'Свой шаблон {versions}', 'Өз үлгісі {versions}'],
  'officialForms.state.draft': ['Draft v{n}', 'Черновик v{n}', 'Жоба v{n}'],
  // The standard the current copy was made from (REQ-944). The kk wording is a machine draft.
  'officialForms.standard.changed': [
    'The standard changed since your copy.',
    'Стандарт изменился с момента создания вашей копии.',
    'Көшірмеңізден кейін стандарт өзгерді.',
  ],
  'officialForms.standard.unknown': [
    'The standard of this copy is not known.',
    'Стандарт этой копии неизвестен.',
    'Бұл көшірменің стандарты белгісіз.',
  ],
  // The one click that copies the new standard (REQ-944, part 5): the button, the line of the print
  // between the two calls and the line of a retire that failed. The kk wording is a machine draft.
  'officialForms.standard.copyNew': [
    'Copy the new standard',
    'Скопировать новый стандарт',
    'Жаңа стандартты көшіру',
  ],
  'officialForms.standard.printBetween': [
    'Until you activate the new draft, printing uses the standard layout.',
    'Пока вы не активируете новый черновик, печать использует стандартный макет.',
    'Жаңа жобаны іске қоспайынша, баспа стандартты макетті пайдаланады.',
  ],
  'officialForms.standard.retireFailed': [
    'The new draft was created, but your old copy could not be retired. Retire it by hand.',
    'Новый черновик создан, но старую копию отозвать не удалось. Отзовите её вручную.',
    'Жаңа жоба жасалды, бірақ ескі көшірмені қайтарып алу мүмкін болмады. Оны қолмен қайтарып алыңыз.',
  ],

  'officialForms.locale.default': ['Both languages', 'Оба языка', 'Екі тіл'],
  'officialForms.locale.ru': ['Russian', 'Русский', 'Орыс тілі'],
  'officialForms.locale.kk': ['Kazakh', 'Казахский', 'Қазақ тілі'],
  // T-5464: the two languages of a paper that holds both of them (the labour contract).
  'officialForms.locale.both': ['Kazakh and Russian', 'Казахский и русский', 'Қазақ және орыс'],

  'officialForms.action.downloadStarter': ['Download starter', 'Скачать заготовку', 'Бастапқы үлгіні жүктеп алу'],
  'officialForms.action.downloadTemplate': ['Download the template', 'Скачать шаблон', 'Үлгіні жүктеп алу'],
  'officialForms.action.upload': ['Upload template', 'Загрузить шаблон', 'Үлгіні жүктеп салу'],
  'officialForms.section.current': ['Current', 'Сейчас', 'Қазір'],
  'officialForms.section.upload': ['Upload a template', 'Загрузка шаблона', 'Үлгіні жүктеп салу'],
  'officialForms.section.versions': ['Versions', 'Версии', 'Нұсқалар'],
  'officialForms.current.standard': ['{lang}: standard layout', '{lang}: стандартная форма', '{lang}: стандартты түр'],
  // The shipped Word form IS the standard form of that form (the design of T-5464: "Now" has one
  // line, "Kazakh and Russian: standard form"), so this line says the same word as the rest of the
  // page and not "template" (the chief designer, 30 Dec 2026).
  'officialForms.current.standardForm': ['{lang}: standard form', '{lang}: стандартная форма', '{lang}: стандартты нысан'],
  'officialForms.current.own': ['{lang}: own template v{n}, active since {date}', '{lang}: свой шаблон v{n}, действует с {date}', '{lang}: өз үлгісі v{n}, {date} күннен бастап белсенді'],
  'officialForms.action.copyDefault': ['Copy the standard form', 'Скопировать стандартную форму', 'Стандартты нысанды көшіру'],
  'officialForms.copy.title': ['Copy the standard form', 'Скопировать стандартную форму', 'Стандартты нысанды көшіру'],
  'officialForms.copy.confirm': ['Copy', 'Скопировать', 'Көшіру'],
  'officialForms.copy.noDefault': [
    'The standard form of your country has no default for this form.',
    'Для этой формы в стандарте вашей страны нет формы по умолчанию.',
    'Бұл нысан үшін еліңіздің стандартында әдепкі нысан жоқ.',
  ],
  'officialForms.toast.copied': ['Copy made: draft v{n}', 'Копия создана: черновик v{n}', 'Көшірме жасалды: v{n} жобасы'],
  'officialForms.howto.title': ['How to edit', 'Как изменить', 'Қалай өзгерту'],
  'officialForms.howto.1': ['Copy the standard form.', 'Скопируйте стандартную форму.', 'Стандартты нысанды көшіріңіз.'],
  'officialForms.howto.download': ['Download the template.', 'Скачайте шаблон.', 'Үлгіні жүктеп алыңыз.'],
  'officialForms.howto.2': ['Download the copy.', 'Скачайте копию.', 'Көшірмені жүктеп алыңыз.'],
  'officialForms.howto.3': [
    'Edit it in Word; insert names only from "Fields you can insert". An unknown name prints blank.',
    'Измените её в Word; вставляйте имена только из списка «Поля для вставки». Неизвестное имя печатается пустым.',
    'Word-та өзгертіңіз; атауларды тек «Енгізуге болатын өрістер» тізімінен қойыңыз. Белгісіз атау бос болып басылады.',
  ],
  'officialForms.howto.4': ['Upload it as a new draft.', 'Загрузите её как новый черновик.', 'Оны жаңа жоба ретінде жүктеп салыңыз.'],
  'officialForms.howto.5': ['Preview it, then activate it.', 'Посмотрите образец и активируйте.', 'Үлгіні қарап, белсендіріңіз.'],
  'officialForms.howto.6': [
    'To return to the standard form, use Switch back to standard.',
    'Чтобы вернуться к стандартной форме, используйте «Вернуть стандартную».',
    'Стандартты нысанға оралу үшін «Стандартқа қайтару» батырмасын пайдаланыңыз.',
  ],
  // T-5464 (the chief designer, 30 Dec 2026): the steps of a SHIPPED Word form speak about the
  // template that was downloaded ("Скачайте шаблон" -- masculine), so the Russian pronoun is "его".
  // The steps of a form with a JSON layout speak about the copy that was downloaded ("Скачайте
  // копию" -- feminine), so those keep "её". The kk has no gender in the pronoun, so its wording
  // is the same in both flows.
  'officialForms.howto.shipped.3': [
    'Edit it in Word; insert names only from "Fields you can insert". An unknown name prints blank.',
    'Измените его в Word; вставляйте имена только из списка «Поля для вставки». Неизвестное имя печатается пустым.',
    'Word-та өзгертіңіз; атауларды тек «Енгізуге болатын өрістер» тізімінен қойыңыз. Белгісіз атау бос болып басылады.',
  ],
  'officialForms.howto.shipped.4': ['Upload it as a new draft.', 'Загрузите его как новый черновик.', 'Оны жаңа жоба ретінде жүктеңіз.'],
  'officialForms.fields.title': ['Fields you can insert', 'Поля для вставки', 'Енгізуге болатын өрістер'],
  'officialForms.fields.search': ['Search', 'Поиск', 'Іздеу'],
  'officialForms.fields.none': ['No field matches', 'Нет подходящих полей', 'Сәйкес өріс жоқ'],
  'officialForms.fields.copy': ['Copy', 'Копировать', 'Көшіру'],
  'officialForms.fields.copied': ['Copied {name}', 'Скопировано {name}', '{name} көшірілді'],
  'officialForms.fields.copyByHand': ['Copy it by hand: {name}', 'Скопируйте вручную: {name}', 'Қолмен көшіріңіз: {name}'],
  'officialForms.fields.formText': ['(form text)', '(текст формы)', '(нысан мәтіні)'],
  'officialForms.fields.group.constants': ['Constants', 'Константы', 'Тұрақты мәндер'],
  'officialForms.fields.group.company': ['Company', 'Организация', 'Ұйым'],
  'officialForms.fields.group.employee': ['Employee', 'Сотрудник', 'Қызметкер'],
  'officialForms.fields.group.document': ['Document', 'Документ', 'Құжат'],
  'officialForms.fields.group.table': ['Table {n}', 'Таблица {n}', '{n}-кесте'],
  'officialForms.fields.group.total': ['Totals {n}', 'Итоги {n}', 'Қорытынды {n}'],
  'officialForms.fields.group.signature': ['Signatures', 'Подписи', 'Қолдар'],
  'officialForms.fields.group.legal': ['Text of the form', 'Текст формы', 'Нысан мәтіні'],
  'officialForms.fields.hint': [
    'Use any name any number of times, or not at all. The names with .kk and .ru print the value in Kazakh and in Russian. A name that is not on this list prints blank.',
    'Любое имя можно использовать сколько угодно раз или не использовать. Имена с .kk и .ru печатают значение на казахском и на русском. Имя, которого нет в этом списке, печатается пустым.',
    'Кез келген атауды қалағаныңызша қолданыңыз немесе мүлде қолданбаңыз. .kk және .ru бар атаулар мәнді қазақша және орысша басады. Бұл тізімде жоқ атау бос басылады.',
  ],
  'officialForms.fields.note.table': [
    'Put these names in one table row; it repeats per document line.',
    'Поместите эти имена в одну строку таблицы; она повторяется для каждой строки документа.',
    'Бұл атауларды кестенің бір жолына қойыңыз; ол құжаттың әр жолына қайталанады.',
  ],
  'officialForms.warning.lead': [
    'The template was uploaded. Check these points:',
    'Шаблон загружен. Проверьте:',
    'Үлгі жүктелді. Мыналарды тексеріңіз:',
  ],
  'officialForms.warning.constant_replaces_system': [
    'A constant of your company replaces a value of the system.',
    'Константа вашей организации заменяет значение системы.',
    'Ұйымыңыздың тұрақты мәні жүйенің мәнін ауыстырады.',
  ],
  'officialForms.tabs.label': ['Official forms sections', 'Разделы официальных форм', 'Ресми нысандар бөлімдері'],
  'officialForms.tabs.forms': ['Forms', 'Формы', 'Нысандар'],
  'officialForms.tabs.constants': ['Constants', 'Константы', 'Тұрақты мәндер'],
  'officialForms.constants.hint': [
    'The same text is printed in every document. Do not enter data of one employee here.',
    'Один и тот же текст печатается во всех документах. Не вносите сюда данные одного сотрудника.',
    'Бірдей мәтін барлық құжатта басылады. Мұнда бір қызметкердің деректерін енгізбеңіз.',
  ],
  'officialForms.constants.list.label': ['Constants', 'Константы', 'Тұрақты мәндер'],
  'officialForms.constants.loading': ['Loading constants', 'Загрузка констант', 'Тұрақты мәндер жүктелуде'],
  'officialForms.constants.empty': [
    'Type a value once and use it in every form, for example the name signer_preamble.',
    'Введите значение один раз и используйте его во всех формах, например имя signer_preamble.',
    'Мәнді бір рет енгізіп, барлық нысанда пайдаланыңыз, мысалы signer_preamble атауы.',
  ],
  'officialForms.constants.add': ['Add constant', 'Добавить константу', 'Тұрақты мән қосу'],
  'officialForms.constants.col.name': ['Name', 'Имя', 'Атауы'],
  'officialForms.constants.col.value': ['Value', 'Значение', 'Мәні'],
  'officialForms.constants.col.kk': ['In Kazakh', 'На казахском', 'Қазақ тілінде'],
  'officialForms.constants.col.ru': ['In Russian', 'На русском', 'Орыс тілінде'],
  'officialForms.constants.col.mark': ['Note', 'Примечание', 'Ескертпе'],
  'officialForms.constants.replaces': ['Replaces a system value', 'Заменяет значение системы', 'Жүйе мәнін ауыстырады'],
  'officialForms.constants.pick': ['Pick a constant to change it.', 'Выберите константу, чтобы изменить её.', 'Өзгерту үшін тұрақты мәнді таңдаңыз.'],
  'officialForms.constants.newTitle': ['New constant', 'Новая константа', 'Жаңа тұрақты мән'],
  'officialForms.constants.name.hint': [
    'Lower-case Latin letters, digits and _, up to 60 characters. Write {example} in the Word file.',
    'Строчные латинские буквы, цифры и _, не более 60 знаков. В файле Word пишите {example}.',
    'Кіші латын әріптері, цифрлар және _, 60 таңбаға дейін. Word файлында {example} деп жазыңыз.',
  ],
  'officialForms.constants.value.hint': [
    'An empty cell is not set: the system value or a blank is printed instead.',
    'Если поле пустое, печатается значение системы, а если его нет, остаётся пустое место.',
    'Өріс бос болса, жүйе мәні басылады, ол да жоқ болса, бос орын қалады.',
  ],
  'officialForms.constants.save': ['Save', 'Сохранить', 'Сақтау'],
  'officialForms.constants.delete': ['Delete', 'Удалить', 'Жою'],
  'officialForms.constants.delete.title': ['Delete the constant?', 'Удалить константу?', 'Тұрақты мәнді жою керек пе?'],
  'officialForms.constants.delete.body': [
    'Forms that use the name {name} will then print the system value or a blank.',
    'Формы с именем {name} будут печатать значение системы или пустое место.',
    '{name} атауы бар нысандар жүйе мәнін немесе бос орынды басады.',
  ],
  'officialForms.constants.cancel': ['Cancel', 'Отмена', 'Бас тарту'],
  'officialForms.constants.saved': ['Saved', 'Сохранено', 'Сақталды'],
  'officialForms.constants.savedReplaces': [
    'Saved. This name replaces a system value in your forms.',
    'Сохранено. Это имя заменяет значение системы в ваших формах.',
    'Сақталды. Бұл атау нысандарыңыздағы жүйе мәнін ауыстырады.',
  ],
  'officialForms.constants.deleted': ['Deleted', 'Удалено', 'Жойылды'],
  'officialForms.constants.error.invalid_name': [
    'Use lower-case Latin letters, digits and _, up to 60 characters.',
    'Используйте строчные латинские буквы, цифры и _, не более 60 знаков.',
    'Кіші латын әріптерін, цифрларды және _ таңбасын пайдаланыңыз, 60 таңбаға дейін.',
  ],
  'officialForms.constants.error.name_taken': ['This name is already used.', 'Это имя уже занято.', 'Бұл атау бос емес.'],
  'officialForms.constants.error.too_many': [
    'The company has reached the limit of constants.',
    'Достигнуто предельное число констант организации.',
    'Ұйымның тұрақты мәндерінің шегіне жетті.',
  ],
  'officialForms.constants.error.too_long': ['Use 500 characters at most.', 'Не более 500 знаков.', '500 таңбадан аспасын.'],
  'officialForms.constants.error.invalid_value': ['This text cannot be stored.', 'Этот текст нельзя сохранить.', 'Бұл мәтінді сақтау мүмкін емес.'],
  'officialForms.constants.error.generic': ['The change was not saved.', 'Изменение не сохранено.', 'Өзгеріс сақталмады.'],
  'officialForms.warning.unknown_name': [
    'Not a field of this form; it prints blank:',
    'Такого поля в форме нет; оно будет напечатано пустым:',
    'Нысанда мұндай өріс жоқ; ол бос басылады:',
  ],
  'officialForms.warning.placeholder_not_filled': [
    'A mark in double braces is not a field name, or formatting splits it; it prints as typed.',
    'Метка в двойных фигурных скобках не является именем поля или разбита форматированием; она напечатается как набрана.',
    'Қос жақшадағы белгі өріс атауы емес немесе пішімдеумен бөлінген; ол терілген күйінде басылады.',
  ],

  'officialForms.upload.language': ['Language of the template', 'Язык шаблона', 'Үлгі тілі'],
  'officialForms.upload.drop': ['Drop a .docx file here', 'Перетащите файл .docx сюда', '.docx файлын осында тастаңыз'],
  'officialForms.upload.limits': ['Word .docx, up to 1 MB', 'Word .docx, до 1 МБ', 'Word .docx, 1 МБ-қа дейін'],
  'officialForms.upload.invalid': ['Choose a .docx file of up to 1 MB.', 'Выберите файл .docx размером до 1 МБ.', '1 МБ-қа дейінгі .docx файлын таңдаңыз.'],
  'officialForms.upload.submit': ['Check and upload', 'Проверить и загрузить', 'Тексеріп, жүктеп салу'],
  'officialForms.upload.cancel': ['Cancel', 'Отмена', 'Бас тарту'],
  'officialForms.toast.accepted': ['Accepted as draft v{n}', 'Принято как черновик v{n}', 'Жоба v{n} ретінде қабылданды'],
  'officialForms.toast.activated': ['Activated v{n}', 'Версия v{n} включена', 'v{n} нұсқасы қосылды'],
  'officialForms.toast.retired': ['Retired v{n}', 'Версия v{n} выведена', 'v{n} нұсқасы шығарылды'],
  'officialForms.toast.rolledBack': ['Rolled back: v{n} is active', 'Откат выполнен: действует v{n}', 'Кері қайтарылды: v{n} белсенді'],
  'officialForms.toast.noFile': ['The file could not be downloaded. Try again.', 'Не удалось скачать файл. Повторите попытку.', 'Файлды жүктеп алу мүмкін болмады. Қайталап көріңіз.'],

  'officialForms.refusal.lead': [
    'The template was not accepted. Fix these points in Word and upload it again:',
    'Шаблон не принят. Исправьте эти места в Word и загрузите его снова:',
    'Үлгі қабылданбады. Мына тұстарды Word-та түзетіп, қайта жүктеп салыңыз:',
  ],
  'officialForms.refusal.leadStale': [
    'This template no longer passes the check: upload a new version made from the current starter.',
    'Этот шаблон больше не проходит проверку: загрузите новую версию, сделанную из текущей заготовки.',
    'Бұл үлгі енді тексеруден өтпейді: ағымдағы бастапқы үлгіден жасалған жаңа нұсқаны жүктеп салыңыз.',
  ],
  'officialForms.refusal.at': ['({place})', '({place})', '({place})'],
  'officialForms.place.table': ['table {n}', 'таблица {n}', 'кесте {n}'],
  'officialForms.place.row': ['row {n}', 'строка {n}', 'жол {n}'],
  'officialForms.place.cell': ['cell {n}', 'ячейка {n}', 'ұяшық {n}'],
  'officialForms.place.paragraph': ['paragraph {n}', 'абзац {n}', 'абзац {n}'],
  'officialForms.place.part': ['part {n}', 'часть {n}', 'бөлім {n}'],
  'officialForms.refusal.unknown': ['The template was refused by a rule this screen has no text for.', 'Шаблон отклонён по правилу, для которого на этом экране нет текста.', 'Үлгі осы экранда мәтіні жоқ ереже бойынша қабылданбады.'],
  'officialForms.refusal.outdated_wording': [
    'This copy was made from the old standard form and no longer prints. Download the template and make your changes in it.',
    'Эта копия сделана из прежней стандартной формы и больше не печатается. Скачайте шаблон и внесите изменения в него.',
    'Бұл көшірме бұрынғы стандартты нысаннан жасалған және енді басылмайды. Үлгіні жүктеп алып, өзгерістерді соған енгізіңіз.',
  ],
  'officialForms.refusal.unknown_form': ['This form is not known to the platform.', 'Эта форма платформе неизвестна.', 'Бұл нысан платформаға белгісіз.'],
  'officialForms.refusal.too_large': ['The file is larger than 1 MB.', 'Файл больше 1 МБ.', 'Файл 1 МБ-тан үлкен.'],
  'officialForms.refusal.infected': ['The virus scan found a threat in the file.', 'Антивирусная проверка нашла угрозу в файле.', 'Вирус тексеруі файлда қауіп тапты.'],
  'officialForms.refusal.scan_unavailable': ['The virus scan is not available right now. Try again later.', 'Антивирусная проверка сейчас недоступна. Повторите позже.', 'Вирус тексеруі қазір қолжетімсіз. Кейінірек қайталаңыз.'],
  'officialForms.refusal.not_docx': ['The file is not a Word .docx document.', 'Файл не является документом Word .docx.', 'Файл Word .docx құжаты емес.'],
  'officialForms.refusal.zip_too_many_entries': ['The file holds too many parts for a Word document.', 'В файле слишком много частей для документа Word.', 'Файлда Word құжаты үшін бөліктер тым көп.'],
  'officialForms.refusal.zip_bad_entry': ['The file has a damaged or unsafe part. Save it again from Word.', 'В файле повреждённая или небезопасная часть. Сохраните его заново из Word.', 'Файлда бүлінген немесе қауіпті бөлік бар. Word-тан қайта сақтаңыз.'],
  'officialForms.refusal.zip_inflated_too_large': ['The file is too large once unpacked.', 'Файл слишком велик в распакованном виде.', 'Файл ашылған күйінде тым үлкен.'],
  'officialForms.refusal.zip_ratio': ['The file is packed in an unusual way. Save it again from Word.', 'Файл упакован необычным образом. Сохраните его заново из Word.', 'Файл әдеттен тыс буып-түйілген. Word-тан қайта сақтаңыз.'],
  'officialForms.refusal.forbidden_part': ['The file contains a part that is not allowed (for example an embedded object).', 'В файле есть недопустимая часть (например, встроенный объект).', 'Файлда рұқсат етілмеген бөлік бар (мысалы, ендірілген нысан).'],
  'officialForms.refusal.image_type': ['An image has a type that is not allowed. Use PNG or JPEG.', 'У изображения недопустимый тип. Используйте PNG или JPEG.', 'Кескіннің түрі рұқсат етілмеген. PNG немесе JPEG қолданыңыз.'],
  'officialForms.refusal.image_too_large': ['An image in the file is too large.', 'Изображение в файле слишком большое.', 'Файлдағы кескін тым үлкен.'],
  'officialForms.refusal.macro_enabled': ['The file contains macros; save it as a plain .docx.', 'Файл содержит макросы; сохраните его как обычный .docx.', 'Файлда макростар бар; оны қарапайым .docx ретінде сақтаңыз.'],
  'officialForms.refusal.xml_unreadable': ['The file content cannot be read. Save it again from Word.', 'Содержимое файла не читается. Сохраните его заново из Word.', 'Файл мазмұны оқылмайды. Word-тан қайта сақтаңыз.'],
  'officialForms.refusal.doctype': ['The file contains a construct that is not allowed. Save it again from Word.', 'Файл содержит недопустимую конструкцию. Сохраните его заново из Word.', 'Файлда рұқсат етілмеген құрылым бар. Word-тан қайта сақтаңыз.'],
  'officialForms.refusal.external_relationship': ['The file links to an outside resource (a link, a remote image or template).', 'Файл ссылается на внешний ресурс (ссылка, удалённая картинка или шаблон).', 'Файл сыртқы ресурсқа сілтейді (сілтеме, қашықтағы сурет немесе үлгі).'],
  'officialForms.refusal.unsupported_reference': ['The file refers to a part this check does not support.', 'Файл ссылается на часть, которую проверка не поддерживает.', 'Файл тексеру қолдамайтын бөлікке сілтейді.'],
  'officialForms.refusal.field_code': ['The file contains a field code (a computed field). Replace it with plain text.', 'Файл содержит код поля (вычисляемое поле). Замените его обычным текстом.', 'Файлда өріс коды (есептелетін өріс) бар. Оны қарапайым мәтінмен ауыстырыңыз.'],
  'officialForms.refusal.tracked_change': ['The file has tracked changes. Accept or reject them all first.', 'В файле есть исправления. Сначала примите или отклоните их все.', 'Файлда түзетулер бар. Алдымен барлығын қабылдаңыз немесе қабылдамаңыз.'],
  'officialForms.refusal.data_binding': ['The file contains a data-bound control that is not allowed.', 'Файл содержит элемент с привязкой к данным, который не допускается.', 'Файлда рұқсат етілмеген деректерге байланған элемент бар.'],

  'officialForms.versions.empty': ['No own templates yet', 'Своих шаблонов пока нет', 'Өз үлгілері әлі жоқ'],
  'officialForms.versions.emptyText': [
    'Download the starter, edit it in Word and upload it.',
    'Скачайте заготовку, отредактируйте её в Word и загрузите.',
    'Бастапқы үлгіні жүктеп алып, Word-та өңдеп, қайта жүктеп салыңыз.',
  ],
  'officialForms.col.version': ['Version', 'Версия', 'Нұсқа'],
  'officialForms.col.language': ['Language', 'Язык', 'Тіл'],
  'officialForms.col.status': ['Status', 'Статус', 'Күйі'],
  'officialForms.col.dates': ['Dates', 'Даты', 'Күндер'],
  'officialForms.col.uploaded': ['uploaded', 'загружена', 'жүктелген'],
  'officialForms.col.activeFrom': ['active from', 'действует с', 'белсенді күні'],
  'officialForms.col.retired': ['retired', 'выведена', 'шығарылған'],
  'officialForms.col.reason': ['Last reason', 'Последняя причина', 'Соңғы себеп'],
  'officialForms.col.actions': ['Actions', 'Действия', 'Әрекеттер'],
  'officialForms.status.draft': ['Draft', 'Черновик', 'Жоба'],
  'officialForms.status.active': ['Active', 'Действует', 'Белсенді'],
  'officialForms.status.retired': ['Retired', 'Выведена', 'Шығарылған'],
  'officialForms.note.copyOf': ['Copy of v{n}', 'Копия v{n}', 'v{n} көшірмесі'],
  'officialForms.row.download': ['Download', 'Скачать', 'Жүктеп алу'],
  'officialForms.row.preview': ['Preview', 'Просмотр', 'Қарау'],
  'officialForms.row.previewRu': ['Preview ru', 'Просмотр ru', 'Қарау ru'],
  'officialForms.row.previewKk': ['Preview kk', 'Просмотр kk', 'Қарау kk'],
  'officialForms.row.activate': ['Activate', 'Включить', 'Қосу'],
  'officialForms.row.discard': ['Discard', 'Отклонить', 'Жою'],
  'officialForms.row.switchBack': ['Switch back to standard', 'Вернуть стандартную форму', 'Стандартты түрге қайтару'],
  'officialForms.row.rollback': ['Restore', 'Восстановить', 'Қалпына келтіру'],
  'officialForms.lock.retired': ['This version is already retired.', 'Эта версия уже выведена.', 'Бұл нұсқа бұрын шығарылған.'],
  'officialForms.lock.rollback': ['Only a version that was active and is now retired can be restored.', 'Восстановить можно только выведенную версию, которая раньше действовала.', 'Тек бұрын белсенді болып, кейін шығарылған нұсқаны қалпына келтіруге болады.'],

  'officialForms.reason.superseded': ['Replaced by a newer version', 'Заменена более новой версией', 'Жаңа нұсқамен ауыстырылған'],
  'officialForms.reason.first_template': ['First own template', 'Первый собственный шаблон', 'Алғашқы өз үлгісі'],
  'officialForms.reason.layout_change': ['Layout changed', 'Изменён макет', 'Макет өзгертілді'],
  'officialForms.reason.correction': ['Correction of the previous version', 'Исправление прежней версии', 'Алдыңғы нұсқаны түзету'],
  'officialForms.reason.other': ['Other', 'Другое', 'Басқа'],
  'officialForms.reason.back_to_standard': ['Back to the standard layout', 'Возврат к стандартной форме', 'Стандартты түрге оралу'],
  'officialForms.reason.draft_not_needed': ['Draft not needed', 'Черновик не нужен', 'Жоба қажет емес'],
  'officialForms.reason.new_version_wrong': ['The newer version is wrong', 'Новая версия неверна', 'Жаңа нұсқа қате'],
  'officialForms.reason.back_to_previous': ['Return to the previous layout', 'Возврат к прежнему макету', 'Алдыңғы макетке оралу'],

  'officialForms.dialog.activate': ['Activate version', 'Включить версию', 'Нұсқаны қосу'],
  'officialForms.dialog.retire': ['Retire version', 'Вывести версию', 'Нұсқаны шығару'],
  'officialForms.dialog.rollback': ['Roll back to version', 'Откат к версии', 'Нұсқаға қайтару'],
  'officialForms.dialog.subtitle': ['{form}, {lang}, v{n}', '{form}, {lang}, v{n}', '{form}, {lang}, v{n}'],
  'officialForms.dialog.reason': ['Reason', 'Причина', 'Себеп'],
  'officialForms.dialog.reasonPlaceholder': ['Choose a reason', 'Выберите причину', 'Себепті таңдаңыз'],
  'officialForms.dialog.confirmActivate': ['Activate', 'Включить', 'Қосу'],
  'officialForms.dialog.confirmRetire': ['Retire', 'Вывести', 'Шығару'],
  'officialForms.dialog.confirmRollback': ['Roll back', 'Откатить', 'Қайтару'],
  'officialForms.dialog.cancel': ['Cancel', 'Отмена', 'Бас тарту'],
  'officialForms.effect.activate': [
    'v{n} becomes the template of this form for {lang}.',
    'v{n} станет шаблоном этой формы для языка: {lang}.',
    'v{n} осы нысанның {lang} үшін үлгісі болады.',
  ],
  'officialForms.effect.activateReplace': [
    'v{n} becomes the template of this form for {lang}; the current v{old} is retired.',
    'v{n} станет шаблоном этой формы для языка: {lang}; действующая v{old} будет выведена.',
    'v{n} осы нысанның {lang} үшін үлгісі болады; қазіргі v{old} шығарылады.',
  ],
  'officialForms.effect.retire': [
    'The form goes back to the standard layout for {lang}.',
    'Форма вернётся к стандартному виду для языка: {lang}.',
    'Нысан {lang} үшін стандартты түрге оралады.',
  ],
  'officialForms.effect.rollback': [
    'A copy of v{n} is made and becomes the template for {lang}.',
    'Будет сделана копия v{n}, и она станет шаблоном для языка: {lang}.',
    'v{n} көшірмесі жасалып, {lang} үшін үлгі болады.',
  ],

  'officialForms.error.not_a_draft': ['This version is no longer a draft. The list was refreshed.', 'Эта версия уже не черновик. Список обновлён.', 'Бұл нұсқа енді жоба емес. Тізім жаңартылды.'],
  'officialForms.error.not_retirable': ['This version is already retired. The list was refreshed.', 'Эта версия уже выведена. Список обновлён.', 'Бұл нұсқа бұрын шығарылған. Тізім жаңартылды.'],
  'officialForms.error.not_rollbackable': ['Only a version that was once active can be rolled back to. The list was refreshed.', 'Откатиться можно только к версии, которая когда-то действовала. Список обновлён.', 'Тек бір кездері белсенді болған нұсқаға қайтаруға болады. Тізім жаңартылды.'],
  'officialForms.error.changed': ['This version changed meanwhile. The list was refreshed.', 'Эта версия тем временем изменилась. Список обновлён.', 'Бұл нұсқа арада өзгерді. Тізім жаңартылды.'],
  'officialForms.error.forbidden': ['You are not allowed to change official form templates.', 'У вас нет права менять шаблоны официальных форм.', 'Ресми нысан үлгілерін өзгертуге рұқсатыңыз жоқ.'],
  'officialForms.error.invalid': ['The request was not accepted. Check the language and the reason.', 'Запрос не принят. Проверьте язык и причину.', 'Сұраныс қабылданбады. Тіл мен себепті тексеріңіз.'],
  'officialForms.error.generic': ['The action failed. Try again.', 'Не удалось выполнить действие. Повторите попытку.', 'Әрекет орындалмады. Қайталап көріңіз.'],
}

/** The words of the shipped forms and of their module groups come from the modules that ship them
 *  (`ModuleDefinition.printForms`), so a new module's form adds no line to this file. */
function moduleWords(locale: OfficialFormsUiLocale): Record<string, string> {
  const words: Record<string, string> = {}
  for (const { id, printForms } of getModulesWithPrintForms()) {
    words[`officialForms.module.${id}`] = printForms.label[locale]
    for (const form of printForms.forms) {
      words[`officialForms.form.${form.id}.code`] = form.code[locale]
      words[`officialForms.form.${form.id}.name`] = form.name[locale]
    }
  }
  return words
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const officialFormsMessages: Record<OfficialFormsUiLocale, Record<string, string>> = {
  en: { ...build(0), ...moduleWords('en') },
  ru: { ...build(1), ...moduleWords('ru') },
  kk: { ...build(2), ...moduleWords('kk') },
}
