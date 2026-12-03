/** Strings of NotificationTemplatesPage (BP-TENANT-ADMIN-26), in the three shipped languages. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface NotificationTemplatesStrings {
  title: string
  scope: string
  keys: string
  customised: string
  platformDefault: string
  locale: string
  subject: string
  body: string
  placeholders: string
  noPlaceholders: string
  save: string
  saved: string
  preview: string
  previewTitle: string
  previewValue: string
  remove: string
  removed: string
  empty: string
  saveFailed: string
}

export const notificationTemplatesMessages: Record<UiLocale, NotificationTemplatesStrings> = {
  en: {
    title: 'Notification templates',
    scope:
      'Edit the wording of the e-mails your company sends. Use only the {placeholders} listed for each template. Without your own text the platform default is sent.',
    keys: 'Templates',
    customised: 'Customised',
    platformDefault: 'Platform default',
    locale: 'Language',
    subject: 'Subject',
    body: 'Text',
    placeholders: 'Placeholders',
    noPlaceholders: 'none',
    save: 'Save',
    saved: 'Saved.',
    preview: 'Preview',
    previewTitle: 'Preview',
    previewValue: 'Sample value for',
    remove: 'Remove my text',
    removed: 'Removed. The platform default is used again.',
    empty: 'No templates are registered.',
    saveFailed: 'The text was refused. Check the subject, the text and the placeholders.',
  },
  ru: {
    title: 'Шаблоны уведомлений',
    scope:
      'Измените текст писем, которые отправляет ваша компания. Используйте только {поля}, перечисленные для каждого шаблона. Без вашего текста отправляется текст платформы.',
    keys: 'Шаблоны',
    customised: 'Изменён',
    platformDefault: 'Текст платформы',
    locale: 'Язык',
    subject: 'Тема',
    body: 'Текст',
    placeholders: 'Поля подстановки',
    noPlaceholders: 'нет',
    save: 'Сохранить',
    saved: 'Сохранено.',
    preview: 'Предпросмотр',
    previewTitle: 'Предпросмотр',
    previewValue: 'Пример значения для',
    remove: 'Удалить мой текст',
    removed: 'Удалено. Снова используется текст платформы.',
    empty: 'Шаблоны не зарегистрированы.',
    saveFailed: 'Текст отклонён. Проверьте тему, текст и поля подстановки.',
  },
  kk: {
    title: 'Хабарландыру үлгілері',
    scope:
      'Компанияңыз жіберетін хаттардың мәтінін өзгертіңіз. Әр үлгі үшін көрсетілген {өрістерді} ғана қолданыңыз. Өз мәтініңіз болмаса, платформа мәтіні жіберіледі.',
    keys: 'Үлгілер',
    customised: 'Өзгертілген',
    platformDefault: 'Платформа мәтіні',
    locale: 'Тіл',
    subject: 'Тақырып',
    body: 'Мәтін',
    placeholders: 'Алмастыру өрістері',
    noPlaceholders: 'жоқ',
    save: 'Сақтау',
    saved: 'Сақталды.',
    preview: 'Алдын ала қарау',
    previewTitle: 'Алдын ала қарау',
    previewValue: 'Мысал мәні:',
    remove: 'Менің мәтінімді жою',
    removed: 'Жойылды. Платформа мәтіні қайта қолданылады.',
    empty: 'Үлгілер тіркелмеген.',
    saveFailed: 'Мәтін қабылданбады. Тақырыпты, мәтінді және өрістерді тексеріңіз.',
  },
}
