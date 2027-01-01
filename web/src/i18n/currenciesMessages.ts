/** currenciesMessages — REQ-827. Message catalog of the Currencies admin screen, en/ru/kk. */
export const CURRENCIES_UI_LOCALES = ['en', 'ru', 'kk'] as const
export type CurrenciesUiLocale = (typeof CURRENCIES_UI_LOCALES)[number]

type Triple = readonly [en: string, ru: string, kk: string]

const UI: Record<string, Triple> = {
  'currencies.title': ['Currencies', 'Валюты', 'Валюталар'],
  'currencies.search.placeholder': [
    'Search by code or name',
    'Поиск по коду или названию',
    'Код немесе атау бойынша іздеу',
  ],
  'currencies.col.code': ['Code', 'Код', 'Код'],
  'currencies.col.name': ['Name', 'Название', 'Атауы'],
  'currencies.col.minorUnits': ['Minor units', 'Дробные единицы', 'Ондық бөлшек'],
  'currencies.col.active': ['Active', 'Активна', 'Белсенді'],
  'currencies.col.tenantCurrency': ['Company currency', 'Валюта компании', 'Компания валютасы'],
  'currencies.switch.disabled': [
    'The company currency is always on',
    'Валюта компании всегда активна',
    'Компания валютасы әрқашан белсенді',
  ],
  'currencies.action.makeTenantCurrency': [
    'Make company currency',
    'Сделать валютой компании',
    'Компания валютасы ету',
  ],
  'currencies.tenantCurrency.mark': ['Company currency', 'Валюта компании', 'Компания валютасы'],
  'currencies.eyebrow': ['Administration', 'Администрирование', 'Әкімшілік'],
  'currencies.lede': [
    'Switch the currencies your company works with on or off and choose the company currency.',
    'Включайте и отключайте валюты, с которыми работает компания, и выберите валюту компании.',
    'Компания жұмыс істейтін валюталарды қосыңыз немесе өшіріңіз және компания валютасын таңдаңыз.',
  ],
  'currencies.toast.saved': ['Currency saved.', 'Валюта сохранена.', 'Валюта сақталды.'],
  'currencies.loadError': [
    'The currency list could not be loaded.',
    'Не удалось загрузить список валют.',
    'Валюталар тізімін жүктеу мүмкін болмады.',
  ],
  'currencies.retry': ['Try again', 'Повторить', 'Қайталау'],
  'currencies.loading': ['Loading currencies', 'Загрузка валют', 'Валюталар жүктелуде'],
  'currencies.emptyAll': ['No currencies yet.', 'Валют пока нет.', 'Әзірге валюта жоқ.'],
  'currencies.empty': [
    'No currencies matched the search.',
    'Нет валют, соответствующих поиску.',
    'Іздеуге сәйкес валюта жоқ.',
  ],
  'currencies.error.currency_is_tenant_currency': [
    'This is the company currency and cannot be switched off.',
    'Это валюта компании, её нельзя отключить.',
    'Бұл компания валютасы, оны өшіруге болмайды.',
  ],
  'currencies.error.currency_unknown': [
    'Unknown currency code.',
    'Неизвестный код валюты.',
    'Белгісіз валюта коді.',
  ],
  'currencies.error.invalid_body': [
    'The request is invalid.',
    'Запрос недействителен.',
    'Сұрау жарамсыз.',
  ],
}

function build(index: 0 | 1 | 2): Record<string, string> {
  return Object.fromEntries(Object.entries(UI).map(([id, triple]) => [id, triple[index]]))
}

export const currenciesMessages: Record<CurrenciesUiLocale, Record<string, string>> = {
  en: build(0),
  ru: build(1),
  kk: build(2),
}
