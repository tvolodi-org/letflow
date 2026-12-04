/** integrationMappingsMessages — BP-DESIGNER-19. Message catalog of the Integration mappings screen, en/ru/kk. */
export const INTEGRATION_MAPPINGS_UI_LOCALES = ['en', 'ru', 'kk'] as const

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'mappings.eyebrow': ['Administration', 'Администрирование', 'Әкімшілік'],
  'mappings.title': ['Integration mappings', 'Маппинги интеграций', 'Интеграция сәйкестіктері'],
  'mappings.lede': [
    'Map the field names of an outside system to your own field names.',
    'Сопоставьте имена полей внешней системы с именами полей вашей организации.',
    'Сыртқы жүйе өрістерінің атауларын өз ұйымыңыздың өріс атауларымен сәйкестендіріңіз.',
  ],
  'mappings.new': ['New mapping', 'Новый маппинг', 'Жаңа сәйкестік'],
  'mappings.loading': ['Loading mappings', 'Загрузка маппингов', 'Сәйкестіктер жүктелуде'],
  'mappings.retry': ['Try again', 'Повторить', 'Қайталау'],
  'mappings.empty': [
    'No mappings yet. Create the first one.',
    'Маппингов пока нет. Создайте первый.',
    'Әзірге сәйкестік жоқ. Біріншісін жасаңыз.',
  ],
  'mappings.col.name': ['Name', 'Название', 'Атауы'],
  'mappings.col.direction': ['Direction', 'Направление', 'Бағыты'],
  'mappings.col.rules': ['Rules', 'Правил', 'Ережелер'],
  'mappings.col.updated': ['Updated', 'Изменён', 'Өзгертілген'],
  'mappings.direction.outbound': ['Outbound', 'Исходящий', 'Шығыс'],
  'mappings.direction.inbound': ['Inbound', 'Входящий', 'Кіріс'],
  'mappings.form.name': ['Name', 'Название', 'Атауы'],
  'mappings.form.direction': ['Direction', 'Направление', 'Бағыты'],
  'mappings.list.label': ['Integration mappings', 'Маппинги интеграций', 'Интеграция сәйкестіктері'],
  'mappings.pick': ['Select a mapping or create a new one.', 'Выберите маппинг или создайте новый.', 'Сәйкестікті таңдаңыз немесе жаңасын жасаңыз.'],
  'mappings.rules.heading': ['Rules', 'Правила', 'Ережелер'],
  'mappings.rule.to': ['Target field', 'Целевое поле', 'Мақсатты өріс'],
  'mappings.rule.kind': ['Source', 'Источник', 'Көзі'],
  'mappings.rule.kind.from': ['Field', 'Поле', 'Өріс'],
  'mappings.rule.kind.const': ['Fixed value', 'Фиксированное значение', 'Тұрақты мән'],
  'mappings.rule.value': ['Value', 'Значение', 'Мән'],
  'mappings.rule.required': ['Required', 'Обязательное', 'Міндетті'],
  'mappings.rule.remove': ['Remove rule', 'Удалить правило', 'Ережені жою'],
  'mappings.rule.add': ['Add rule', 'Добавить правило', 'Ереже қосу'],
  'mappings.save': ['Save', 'Сохранить', 'Сақтау'],
  'mappings.close': ['Close', 'Закрыть', 'Жабу'],
  'mappings.delete': ['Delete', 'Удалить', 'Жою'],
  'mappings.delete.title': ['Delete mapping?', 'Удалить маппинг?', 'Сәйкестік жойылсын ба?'],
  'mappings.delete.body': [
    'The mapping will be removed. This cannot be undone.',
    'Маппинг будет удалён. Это действие нельзя отменить.',
    'Сәйкестік жойылады. Мұны қайтару мүмкін емес.',
  ],
  'mappings.cancel': ['Cancel', 'Отмена', 'Бас тарту'],
  'mappings.toast.saved': ['Mapping saved.', 'Маппинг сохранён.', 'Сәйкестік сақталды.'],
  'mappings.toast.deleted': ['Mapping deleted.', 'Маппинг удалён.', 'Сәйкестік жойылды.'],
  'mappings.error.invalid': [
    'The mapping is not valid. Check the name and every rule.',
    'Маппинг недействителен. Проверьте название и каждое правило.',
    'Сәйкестік жарамсыз. Атауын және әр ережені тексеріңіз.',
  ],
  'mappings.error.in_use': [
    'A webhook subscription still uses this mapping.',
    'Этот маппинг всё ещё используется подпиской вебхука.',
    'Бұл сәйкестікті вебхук жазылымы әлі пайдаланады.',
  ],
  'mappings.error.generic': [
    'The change was not saved. Try again.',
    'Изменение не сохранено. Повторите попытку.',
    'Өзгеріс сақталмады. Қайталап көріңіз.',
  ],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const integrationMappingsMessages: Record<'en' | 'ru' | 'kk', Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}
