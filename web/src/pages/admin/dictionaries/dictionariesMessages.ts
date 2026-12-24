/** dictionariesMessages — the message catalogue of the Dictionaries settings screen (reference dictionaries,
 *  slice 2, T-4774; BP-PLATFORM-69), en/ru/kk. The kk wording is a machine draft: a native speaker checks it. */
import { createModuleIntlProvider } from '@/i18n/createModuleIntlProvider'
import type { UiLocale } from '@/i18n/uiLocaleStore'

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'dictionaries.eyebrow': ['Settings · Dictionaries', 'Настройки · Справочники', 'Баптау · Анықтамалықтар'],
  'dictionaries.title': ['Dictionaries', 'Справочники', 'Анықтамалықтар'],
  'dictionaries.lede': [
    'The reference lists the forms choose from. System values come with the platform and cannot be changed; add your own values, rename them or hide them.',
    'Списки, из которых выбирают значения в формах. Системные значения поставляются с платформой и не меняются; добавляйте свои значения, переименовывайте и скрывайте их.',
    'Пішіндерде таңдалатын тізімдер. Жүйелік мәндер платформамен келеді және өзгертілмейді; өз мәндеріңізді қосыңыз, атын өзгертіңіз немесе жасырыңыз.',
  ],
  'dictionaries.list.label': ['Dictionaries', 'Справочники', 'Анықтамалықтар'],
  'dictionaries.col.dictionary': ['Dictionary', 'Справочник', 'Анықтамалық'],
  'dictionaries.name.countries': ['Countries', 'Страны', 'Елдер'],
  'dictionaries.name.legal_document_types': ['Legal document types', 'Виды правовых документов', 'Құқықтық құжат түрлері'],
  'dictionaries.name.state_organizations': ['State organizations', 'Государственные органы', 'Мемлекеттік органдар'],
  'dictionaries.name.education_levels': ['Education levels', 'Уровни образования', 'Білім деңгейлері'],
  'dictionaries.pick': ['Choose a dictionary on the left.', 'Выберите справочник слева.', 'Сол жақтан анықтамалықты таңдаңыз.'],
  'dictionaries.empty': ['No dictionaries.', 'Справочников нет.', 'Анықтамалықтар жоқ.'],
  'dictionaries.emptyText': ['Nothing to show.', 'Нечего показывать.', 'Көрсететін ештеңе жоқ.'],
  'dictionaries.loading': ['Loading…', 'Загрузка…', 'Жүктелуде…'],
  'dictionaries.retry': ['Retry', 'Повторить', 'Қайталау'],
  'dictionaries.loadError': ['The values could not be loaded.', 'Не удалось загрузить значения.', 'Мәндерді жүктеу мүмкін болмады.'],
  'dictionaries.values.empty': ['This dictionary has no values yet.', 'В этом справочнике пока нет значений.', 'Бұл анықтамалықта әзірге мән жоқ.'],
  'dictionaries.values.emptyText': [
    'Add the first value with the button above.',
    'Добавьте первое значение кнопкой выше.',
    'Бірінші мәнді жоғарғы батырмамен қосыңыз.',
  ],
  'dictionaries.col.code': ['Code', 'Код', 'Код'],
  'dictionaries.col.name': ['Name', 'Название', 'Атауы'],
  'dictionaries.col.origin': ['Origin', 'Источник', 'Дереккөз'],
  'dictionaries.col.status': ['Status', 'Статус', 'Күйі'],
  'dictionaries.origin.system': ['System, read-only', 'Системное, только чтение', 'Жүйелік, тек оқу'],
  'dictionaries.origin.tenant': ['Your own', 'Ваше', 'Өзіңіздікі'],
  'dictionaries.status.active': ['In use', 'Используется', 'Қолданыста'],
  'dictionaries.status.hidden': ['Hidden', 'Скрыто', 'Жасырылған'],
  'dictionaries.add.title': ['Add a value', 'Добавить значение', 'Мән қосу'],
  'dictionaries.add.submit': ['Add', 'Добавить', 'Қосу'],
  'dictionaries.search.label': ['Search values', 'Поиск по значениям', 'Мәндерді іздеу'],
  'dictionaries.search.placeholder': ['Code or name', 'Код или название', 'Код немесе атауы'],
  'dictionaries.search.count': [
    '{shown} of {total} values shown',
    'Показано {shown} из {total} значений',
    '{total} мәннен {shown} көрсетілген',
  ],
  'dictionaries.search.clear': ['Clear search', 'Очистить поиск', 'Іздеуді тазарту'],
  // The search finds nothing: the text of the picker of the same feature ("Nothing found for this search."),
  // so the two lists of the screen say the same thing in the same words.
  'dictionaries.search.empty': [
    'Nothing found for this search.',
    'По этому запросу ничего не найдено.',
    'Бұл сұраныс бойынша ештеңе табылмады.',
  ],
  'dictionaries.field.code': ['Code', 'Код', 'Код'],
  'dictionaries.field.code.hint': [
    'A letter or a digit first, then letters, digits, - or _',
    'Сначала буква или цифра, потом буквы, цифры, - или _',
    'Алдымен әріп немесе сан, содан кейін әріп, сан, - немесе _',
  ],
  'dictionaries.field.nameKk': ['Name in Kazakh', 'Название по-казахски', 'Атауы қазақша'],
  'dictionaries.field.nameRu': ['Name in Russian', 'Название по-русски', 'Атауы орысша'],
  'dictionaries.field.nameEn': ['Name in English', 'Название по-английски', 'Атауы ағылшынша'],
  'dictionaries.edit': ['Rename', 'Переименовать', 'Атын өзгерту'],
  'dictionaries.save': ['Save', 'Сохранить', 'Сақтау'],
  'dictionaries.cancel': ['Cancel', 'Отмена', 'Бас тарту'],
  'dictionaries.hide': ['Hide', 'Скрыть', 'Жасыру'],
  'dictionaries.show': ['Show', 'Показать', 'Көрсету'],
  'dictionaries.systemNote': [
    'A system value cannot be changed',
    'Системное значение изменить нельзя',
    'Жүйелік мәнді өзгертуге болмайды',
  ],
  'dictionaries.preview.label': ['Preview of the picker', 'Предпросмотр выбора', 'Таңдауды алдын ала қарау'],
  'dictionaries.preview.hint': [
    'This is how the dictionary appears in a form.',
    'Так справочник выглядит в форме.',
    'Анықтамалық пішінде осылай көрінеді.',
  ],
  'dictionaries.usedBy.title': ['Used by', 'Где используется', 'Қолданылатын жерлер'],
  'dictionaries.usedBy.none': [
    'Not used by any module yet.',
    'Пока не используется ни одним модулем.',
    'Әзірге ешбір модуль қолданбайды.',
  ],
  'dictionaries.usedBy.col.module': ['Module', 'Модуль', 'Қолданба модулі'],
  'dictionaries.usedBy.col.entity': ['Record type', 'Тип записи', 'Жазба түрі'],
  'dictionaries.usedBy.col.field': ['Field', 'Поле', 'Өріс'],
  'dictionaries.usedBy.countries': ['Countries of the system values', 'Страны системных значений', 'Жүйелік мәндердің елдері'],
  'dictionaries.toast.added': ['The value is added.', 'Значение добавлено.', 'Мән қосылды.'],
  'dictionaries.toast.saved': ['The value is saved.', 'Значение сохранено.', 'Мән сақталды.'],
  'dictionaries.error.codeTaken': ['This code is already used in the dictionary.', 'Этот код уже есть в справочнике.', 'Бұл код анықтамалықта бар.'],
  'dictionaries.error.codeInvalid': [
    'Start with a letter or a digit, then use 1–32 letters, digits, - or _.',
    'Начните с буквы или цифры, затем используйте 1–32 букв, цифр, - или _.',
    'Әріп немесе саннан бастаңыз, содан кейін 1–32 әріп, сан, - немесе _ қолданыңыз.',
  ],
  'dictionaries.error.namesInvalid': ['Give the name in all three languages.', 'Укажите название на всех трёх языках.', 'Атауын үш тілде де көрсетіңіз.'],
  'dictionaries.error.sortInvalid': ['The sort number is not valid.', 'Некорректный порядковый номер.', 'Реттік нөмір дұрыс емес.'],
  'dictionaries.error.systemReadOnly': ['A system value cannot be changed.', 'Системное значение изменить нельзя.', 'Жүйелік мәнді өзгертуге болмайды.'],
  'dictionaries.error.forbidden': ['You are not allowed to change dictionaries.', 'У вас нет прав менять справочники.', 'Анықтамалықтарды өзгертуге рұқсатыңыз жоқ.'],
  'dictionaries.error.generic': ['The value could not be saved. Try again.', 'Не удалось сохранить значение. Повторите.', 'Мәнді сақтау мүмкін болмады. Қайталаңыз.'],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const dictionariesMessages: Record<UiLocale, Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}

export const DictionariesIntlProvider = createModuleIntlProvider(dictionariesMessages)
