/** moduleSettingsMessages — strings of the "Module settings" card on the company settings page
 *  (T-4820: the assets count/reminder settings and the HR unlinked kinds moved here; en, ru, kk). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface ModuleSettingsCatalog {
  sectionTitle: string
  lede: string
  signerRole: string
  signerRoleHint: string
  signerRoleError: string
  freeze: string
  freezeError: string
  leadDays: string
  leadDaysError: string
  unlinkedKinds: string
  unlinkedKindsHint: string
  unlinkedKindsError: string
  save: string
  saved: string
  saveError: string
  loading: string
}

export const moduleSettingsMessages: Record<UiLocale, ModuleSettingsCatalog> = {
  en: {
    sectionTitle: 'Module settings',
    lede: 'Settings of the assets and HR modules. An empty field keeps the module default (or the value the module already had).',
    signerRole: 'Assets: role that signs a count sheet',
    signerRoleHint: 'Up to 128 characters. Empty: accountant.',
    signerRoleError: 'Enter a role name of 1 to 128 characters.',
    freeze: 'Assets: longest freeze of locations during a count, minutes (1 to 5760)',
    freezeError: 'Enter a whole number from 1 to 5760.',
    leadDays: 'Assets: remind about an expiry this many days ahead (1 to 3650)',
    leadDaysError: 'Enter a whole number from 1 to 3650.',
    unlinkedKinds: 'HR: documents offered under "New document" on the employee card',
    unlinkedKindsHint: 'Order kinds separated by commas, for example bonus.',
    unlinkedKindsError: 'Use lower-case names with letters, digits and underscores, without repeats and not cancellation.',
    save: 'Save',
    saved: 'Module settings saved.',
    saveError: 'Could not save the module settings.',
    loading: 'Loading company settings',
  },
  ru: {
    sectionTitle: 'Настройки модулей',
    lede: 'Настройки модулей учёта имущества и кадров. Пустое поле оставляет значение модуля по умолчанию (или то, что уже было в модуле).',
    signerRole: 'Имущество: роль, подписывающая опись инвентаризации',
    signerRoleHint: 'До 128 символов. Пусто: бухгалтер (accountant).',
    signerRoleError: 'Введите название роли от 1 до 128 символов.',
    freeze: 'Имущество: самая долгая заморозка мест при инвентаризации, минут (от 1 до 5760)',
    freezeError: 'Введите целое число от 1 до 5760.',
    leadDays: 'Имущество: напоминать об окончании срока за столько дней (от 1 до 3650)',
    leadDaysError: 'Введите целое число от 1 до 3650.',
    unlinkedKinds: 'Кадры: документы в меню «Новый документ» на карточке сотрудника',
    unlinkedKindsHint: 'Виды приказов через запятую, например bonus.',
    unlinkedKindsError: 'Строчные имена из букв, цифр и подчёркиваний, без повторов и без cancellation.',
    save: 'Сохранить',
    saved: 'Настройки модулей сохранены.',
    saveError: 'Не удалось сохранить настройки модулей.',
    loading: 'Загрузка настроек компании',
  },
  kk: {
    sectionTitle: 'Модуль баптаулары',
    lede: 'Мүлік және кадр модульдерінің баптаулары. Бос өріс модульдің әдепкі мәнін (немесе модульде бұрыннан болған мәнді) сақтайды.',
    signerRole: 'Мүлік: түгендеу тізіміне қол қоятын рөл',
    signerRoleHint: '128 таңбаға дейін. Бос: бухгалтер (accountant).',
    signerRoleError: 'Рөл атауын 1-ден 128 таңбаға дейін енгізіңіз.',
    freeze: 'Мүлік: түгендеу кезінде орындарды қатыруға болатын ең ұзақ уақыт, минут (1-ден 5760-қа дейін)',
    freezeError: '1-ден 5760-қа дейінгі бүтін сан енгізіңіз.',
    leadDays: 'Мүлік: мерзім біткенін осынша күн бұрын еске салу (1-ден 3650-ге дейін)',
    leadDaysError: '1-ден 3650-ге дейінгі бүтін сан енгізіңіз.',
    unlinkedKinds: 'Кадрлар: қызметкер карточкасындағы «Жаңа құжат» мәзіріндегі құжаттар',
    unlinkedKindsHint: 'Бұйрық түрлері үтір арқылы, мысалы bonus.',
    unlinkedKindsError: 'Әріп, цифр және асты сызылған кіші әріпті атаулар, қайталаусыз және cancellation-сыз.',
    save: 'Сақтау',
    saved: 'Модуль баптаулары сақталды.',
    saveError: 'Модуль баптауларын сақтау мүмкін болмады.',
    loading: 'Компания баптаулары жүктелуде',
  },
}
