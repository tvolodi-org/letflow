/** mySettingsMessages — strings of "My settings" and of the tenant document-layout default (en, ru, kk). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface MySettingsCatalog {
  link: string
  eyebrow: string
  title: string
  lede: string
  sectionTitle: string
  legend: string
  save: string
  useDefault: string
  saved: string
  saveError: string
  loading: string
  tenantDefaultIs: string
  tenantSectionTitle: string
  tenantLegend: string
  tenantLede: string
  tenantSaved: string
  /** T-5759: the section of the e-mail copy of the bell. */
  notificationsSectionTitle: string
  emailSwitchLabel: string
  /** The hint under the switch while the company has the e-mail channel on. */
  emailHint: string
  /** The hint under the switch while the company has the e-mail channel off. */
  emailCompanyOffHint: string
}

export const mySettingsMessages: Record<UiLocale, MySettingsCatalog> = {
  en: {
    link: 'My settings',
    eyebrow: 'Account',
    title: 'My settings',
    lede: 'How the system works for you.',
    sectionTitle: 'Document layout',
    legend: 'Layout of document forms',
    save: 'Save',
    useDefault: 'Use the company default',
    saved: 'Settings saved.',
    saveError: 'Could not save the settings.',
    loading: 'Loading settings',
    tenantDefaultIs: 'Company default:',
    tenantSectionTitle: 'Document layout (default for all users)',
    tenantLegend: 'Default layout of document forms',
    tenantLede: 'Users who have not chosen their own layout see this one.',
    tenantSaved: 'Company default saved.',
    notificationsSectionTitle: 'Notifications',
    emailSwitchLabel: 'Send me an e-mail when a task is assigned to me',
    emailHint: 'The notification in the bell always arrives.',
    emailCompanyOffHint: 'E-mails are currently off for the whole company.',
  },
  ru: {
    link: 'Мои настройки',
    eyebrow: 'Учётная запись',
    title: 'Мои настройки',
    lede: 'Как система работает для вас.',
    sectionTitle: 'Расположение документа',
    legend: 'Расположение форм документов',
    save: 'Сохранить',
    useDefault: 'Использовать значение организации',
    saved: 'Настройки сохранены.',
    saveError: 'Не удалось сохранить настройки.',
    loading: 'Загрузка настроек',
    tenantDefaultIs: 'Значение организации:',
    tenantSectionTitle: 'Расположение документа (по умолчанию для всех)',
    tenantLegend: 'Расположение форм документов по умолчанию',
    tenantLede: 'Пользователи, не выбравшие своё расположение, видят это.',
    tenantSaved: 'Значение организации сохранено.',
    notificationsSectionTitle: 'Уведомления',
    emailSwitchLabel: 'Присылать письмо, когда мне назначили задачу',
    emailHint: 'Уведомление в колокольчике приходит всегда.',
    emailCompanyOffHint: 'Сейчас письма выключены для всей компании.',
  },
  kk: {
    link: 'Менің баптауларым',
    eyebrow: 'Есептік жазба',
    title: 'Менің баптауларым',
    lede: 'Жүйе сізге қалай жұмыс істейді.',
    sectionTitle: 'Құжат орналасуы',
    legend: 'Құжат формаларының орналасуы',
    save: 'Сақтау',
    useDefault: 'Ұйымның мәнін қолдану',
    saved: 'Баптаулар сақталды.',
    saveError: 'Баптауларды сақтау мүмкін болмады.',
    loading: 'Баптаулар жүктелуде',
    tenantDefaultIs: 'Ұйымның мәні:',
    tenantSectionTitle: 'Құжат орналасуы (барлығына әдепкі)',
    tenantLegend: 'Құжат формаларының әдепкі орналасуы',
    tenantLede: 'Өз орналасуын таңдамаған пайдаланушылар осыны көреді.',
    tenantSaved: 'Ұйымның мәні сақталды.',
    notificationsSectionTitle: 'Хабарландырулар',
    emailSwitchLabel: 'Тапсырма тағайындалғанда маған хат жіберіңіз',
    emailHint: 'Қоңыраушадағы хабарландыру әрқашан келеді.',
    emailCompanyOffHint: 'Қазір хаттар барлық ұйым үшін өшірулі.',
  },
}
