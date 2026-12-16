/** conclusionWarningsMessages — strings of the "Conclusion warnings" card on the company settings
 *  page (T-4605, slice S8 of docs/bp/stock/conclusions.md section 6; en, ru, kk). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface ConclusionWarningsCatalog {
  sectionTitle: string
  lede: string
  daysLabel: string
  daysError: string
  recipientsLabel: string
  recipientsHint: string
  searchLabel: string
  searchPlaceholder: string
  search: string
  recipientsEmpty: string
  recipientsEmptySearch: string
  recipientsLimit: string
  recipientUnreadable: string
  save: string
  saved: string
  saveError: string
  loading: string
  usersLoading: string
}

export const conclusionWarningsMessages: Record<UiLocale, ConclusionWarningsCatalog> = {
  en: {
    sectionTitle: 'Conclusion warnings',
    lede: 'Warn the chosen users by e-mail before a customs conclusion (ТН ВЭД) ends. Without a chosen user nobody is warned.',
    daysLabel: 'Warn this many days before the end (1 to 365)',
    daysError: 'Enter a whole number of days from 1 to 365.',
    recipientsLabel: 'Users to warn',
    recipientsHint: 'Choose up to 20 users of the company. An empty list means nobody is warned.',
    searchLabel: 'Find a user',
    searchPlaceholder: 'Name, e-mail or login',
    search: 'Find',
    recipientsEmpty: 'No users to choose.',
    recipientsEmptySearch: 'No user matches the search.',
    recipientsLimit: 'The first 100 users are listed. Use the search to narrow the list.',
    recipientUnreadable: 'This chosen user could not be read.',
    save: 'Save',
    saved: 'Conclusion warnings saved.',
    saveError: 'Could not save the conclusion warnings.',
    loading: 'Loading company settings',
    usersLoading: 'Loading the users of the company',
  },
  ru: {
    sectionTitle: 'Предупреждения об окончании заключений',
    lede: 'Предупреждать выбранных сотрудников по почте за N дней до окончания заключения (ТН ВЭД). Без выбранного сотрудника никто не предупреждается.',
    daysLabel: 'Предупреждать за это количество дней до окончания (от 1 до 365)',
    daysError: 'Введите целое число дней от 1 до 365.',
    recipientsLabel: 'Кого предупреждать',
    recipientsHint: 'Выберите до 20 сотрудников компании. Пустой список — никто не предупреждается.',
    searchLabel: 'Найти сотрудника',
    searchPlaceholder: 'Имя, почта или логин',
    search: 'Найти',
    recipientsEmpty: 'Некого выбрать.',
    recipientsEmptySearch: 'Сотрудник не найден.',
    recipientsLimit: 'Показаны первые 100 сотрудников. Уточните поиск, чтобы сузить список.',
    recipientUnreadable: 'Не удалось прочитать данные выбранного сотрудника.',
    save: 'Сохранить',
    saved: 'Предупреждения об окончании заключений сохранены.',
    saveError: 'Не удалось сохранить предупреждения об окончании заключений.',
    loading: 'Загрузка настроек организации',
    usersLoading: 'Загрузка сотрудников организации',
  },
  kk: {
    sectionTitle: 'Қорытындылардың аяқталуы туралы ескертулер',
    lede: 'Тану бағасы (ТН ВЭД) қорытындысы аяқталғанған дейін таңдалған қызметкерлерге электрондық поштамен ескерту жіберіледі. Қызметкер таңдалмаса, ескерту жіберілмейді.',
    daysLabel: 'Осы күн саны бойынша аяқталудан бұрын ескерту (1-ден 365-ке дейін)',
    daysError: '1-ден 365-ке дейін бүтін күн санын енгізіңіз.',
    recipientsLabel: 'Кімге ескерту жіберіледі',
    recipientsHint: 'Ұйымның 20 қызметкеріне дейін таңдаңыз. Тізім бос болса, ескерту жіберілмейді.',
    searchLabel: 'Қызметкерді табу',
    searchPlaceholder: 'Аты, поштасы немесе логині',
    search: 'Табу',
    recipientsEmpty: 'Таңдайтын қызметкер жоқ.',
    recipientsEmptySearch: 'Қызметкер табылмады.',
    recipientsLimit: 'Бірінші 100 қызметкер көрсетілген. Тізімді нақтылау үшін іздеуді қолданыңыз.',
    recipientUnreadable: 'Таңдалған қызметкердің мәліметтерін оқу мүмкін болмады.',
    save: 'Сақтау',
    saved: 'Қорытындылардың аяқталуы туралы ескертулер сақталды.',
    saveError: 'Ескертулерді сақтау мүмкін болмады.',
    loading: 'Ұйым баптаулары жүктелуде',
    usersLoading: 'Ұйым қызметкерлері жүктелуде',
  },
}
