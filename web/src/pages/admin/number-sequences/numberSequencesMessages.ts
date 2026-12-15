/** numberSequencesMessages — T-3813. Message catalog of the Number sequences admin screen, en/ru/kk.
 *  The ru/kk wording is a machine draft: a native speaker checks it (same note as navMessages.ts). */
export const NUMBER_SEQUENCES_UI_LOCALES = ['en', 'ru', 'kk'] as const
export type NumberSequencesUiLocale = (typeof NUMBER_SEQUENCES_UI_LOCALES)[number]

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'numberSequences.eyebrow': ['Company administration', 'Администрирование организации', 'Ұйымды әкімшілендіру'],
  'numberSequences.title': ['Number sequences', 'Нумерация документов', 'Құжаттарды нөмірлеу'],
  'numberSequences.lede': [
    'Set the number format of a document type: prefix, digits and whether the count restarts every year. A definition cannot be changed afterwards.',
    'Задайте формат номера для типа документа: префикс, число цифр и сброс счётчика каждый год. Созданное определение изменить нельзя.',
    'Құжат түрінің нөмір пішімін белгілеңіз: префикс, цифр саны және санауыш жыл сайын нөлден басталады ма. Жасалған анықтаманы өзгертуге болмайды.',
  ],
  'numberSequences.new': ['New sequence', 'Новая нумерация', 'Жаңа нөмірлеу'],
  'numberSequences.col.key': ['Key', 'Ключ', 'Кілт'],
  'numberSequences.col.entityType': ['Document type', 'Тип документа', 'Құжат түрі'],
  'numberSequences.col.example': ['Number looks like', 'Вид номера', 'Нөмір түрі'],
  'numberSequences.col.period': ['Restarts', 'Сброс', 'Нөлден бастау'],
  'numberSequences.col.created': ['Created', 'Создано', 'Жасалған'],
  'numberSequences.period.year': ['Every year', 'Каждый год', 'Жыл сайын'],
  'numberSequences.period.none': ['Never', 'Никогда', 'Ешқашан'],
  'numberSequences.loading': ['Loading number sequences', 'Загрузка нумерации', 'Нөмірлеу жүктелуде'],
  'numberSequences.retry': ['Try again', 'Повторить', 'Қайталау'],
  'numberSequences.empty': ['No number sequences yet', 'Нумерация ещё не задана', 'Нөмірлеу әлі белгіленбеген'],
  'numberSequences.emptyText': [
    'Create the first one to choose how document numbers look.',
    'Создайте первую, чтобы выбрать вид номеров документов.',
    'Құжат нөмірлерінің түрін таңдау үшін алғашқысын жасаңыз.',
  ],
  'numberSequences.dialog.title': ['New number sequence', 'Новая нумерация', 'Жаңа нөмірлеу'],
  'numberSequences.field.key': ['Key', 'Ключ', 'Кілт'],
  'numberSequences.field.entityType': ['Document type', 'Тип документа', 'Құжат түрі'],
  'numberSequences.field.prefix': ['Prefix', 'Префикс', 'Нөмір префиксі'],
  'numberSequences.field.prefixHint': ['1 to 8 letters or digits', 'От 1 до 8 букв или цифр', '1-ден 8-ге дейін әріп немесе сан'],
  'numberSequences.field.padding': ['Digits', 'Число цифр', 'Цифр саны'],
  'numberSequences.field.paddingHint': ['1 to 12', 'От 1 до 12', '1-ден 12-ге дейін'],
  'numberSequences.field.period': ['Restart the count', 'Сбрасывать счётчик', 'Санауышты нөлден бастау'],
  'numberSequences.preview': ['Example: {example}', 'Пример: {example}', 'Мысал: {example}'],
  'numberSequences.required': ['Fill in this field', 'Заполните это поле', 'Бұл өрісті толтырыңыз'],
  'numberSequences.invalidPrefix': [
    'The prefix is 1 to 8 letters or digits.',
    'Префикс: от 1 до 8 букв или цифр.',
    'Префикс: 1-ден 8-ге дейін әріп немесе сан.',
  ],
  'numberSequences.invalidPadding': ['Enter a number from 1 to 12.', 'Введите число от 1 до 12.', '1-ден 12-ге дейінгі санды енгізіңіз.'],
  'numberSequences.confirm': ['Create', 'Создать', 'Жасау'],
  'numberSequences.cancel': ['Cancel', 'Отмена', 'Бас тарту'],
  'numberSequences.toast.saved': ['Number sequence created', 'Нумерация создана', 'Нөмірлеу жасалды'],
  'numberSequences.error.invalid': [
    'The definition is not valid or the key or document type is already used.',
    'Определение неверно, либо ключ или тип документа уже используются.',
    'Анықтама жарамсыз немесе кілт не құжат түрі қолданылып тұр.',
  ],
  'numberSequences.error.type': [
    'This document type cannot be numbered.',
    'Для этого типа документа нумерация невозможна.',
    'Бұл құжат түрін нөмірлеу мүмкін емес.',
  ],
  'numberSequences.error.forbidden': [
    'You are not allowed to create number sequences.',
    'У вас нет права создавать нумерацию.',
    'Нөмірлеуді жасауға рұқсатыңыз жоқ.',
  ],
  'numberSequences.error.generic': [
    'The number sequence could not be saved. Try again.',
    'Не удалось сохранить нумерацию. Повторите попытку.',
    'Нөмірлеуді сақтау мүмкін болмады. Қайталап көріңіз.',
  ],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const numberSequencesMessages: Record<NumberSequencesUiLocale, Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}
