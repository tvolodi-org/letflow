/** Strings of NotificationTemplatesPage (BP-TENANT-ADMIN-26), in the three shipped languages. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export type NotificationTemplatesStrings = {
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
  /** F13: the language of the person opens the page; a language without the company's own text says so. */
  noText: string
  languagesWithText: string
  /** A change of the language with text that is not saved asks first. */
  unsavedTitle: string
  unsavedText: string
  changeLanguage: string
  keepEditing: string
  /** The header of the list of templates and of its column of the state. */
  colTemplate: string
  colState: string
  /**
   * The names of the languages the chooser offers (T-5433). Every word the screen shows is in this
   * catalogue, so the name of a language is here too and not only in the shared store of the shell.
   *
   * Each language writes the names in ITS OWN language, as the other language choosers of the
   * product do: the exam builder (`web/src/modules/exam/examMessages.ts`), the widget of a
   * localized text (`web/src/i18n/entitiesMessages.ts`) and the voice module
   * (`web/src/modules/stock/voice/voiceStrings.ts`).
   */
  localeEn: string
  localeRu: string
  localeKk: string
}

/**
 * The name of every template key of the registry (T-5433): the list shows names, not codes. The name is the
 * subject of the platform text of the key without its placeholders. A key that is not in this table (a key of
 * a later version of the registry) shows its code.
 */
export const notificationTemplateNames: Record<UiLocale, Record<string, string>> = {
  en: {
    asset_expiry_reminder: 'Asset expiry reminder',
    exam_assigned: 'Exam assigned',
    exam_reminder: 'Exam reminder',
    exam_result: 'Exam result',
    password_reset_hint: 'Set a new password',
    problem_report_handled: 'Problem report handled',
    problem_report_status: 'Problem report status',
    stock_conclusion_expiry: 'Conclusion expiry',
    task_assigned: 'Task assigned',
    tenant_registered: 'Tenant registered',
  },
  ru: {
    asset_expiry_reminder: 'Напоминание об окончании срока актива',
    exam_assigned: 'Экзамен назначен',
    exam_reminder: 'Напоминание об экзамене',
    exam_result: 'Результат экзамена',
    password_reset_hint: 'Установите новый пароль',
    problem_report_handled: 'Обращение обработано',
    problem_report_status: 'Статус обращения',
    stock_conclusion_expiry: 'Окончание срока заключения',
    task_assigned: 'Назначена задача',
    tenant_registered: 'Компания зарегистрирована',
  },
  kk: {
    asset_expiry_reminder: 'Активтің мерзімі аяқталуы туралы ескерту',
    exam_assigned: 'Емтихан тағайындалды',
    exam_reminder: 'Емтихан ескертуі',
    exam_result: 'Емтихан нәтижесі',
    password_reset_hint: 'Жаңа пароль орнатыңыз',
    problem_report_handled: 'Өтініш өңделді',
    problem_report_status: 'Өтіністің мәртебесі',
    stock_conclusion_expiry: 'Қорытындының мерзімі аяқталады',
    task_assigned: 'Тапсырма тағайындалды',
    tenant_registered: 'Компания тіркелді',
  },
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
    noText: 'There is no text of the company in this language for this template. The platform text is sent.',
    languagesWithText: 'The company has its own text in:',
    unsavedTitle: 'The text is not saved',
    unsavedText: 'Changing the language loses the text you have not saved.',
    changeLanguage: 'Change the language',
    keepEditing: 'Keep editing',
    colTemplate: 'Template',
    colState: 'State',
    localeEn: 'English',
    localeRu: 'Russian',
    localeKk: 'Kazakh',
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
    noText: 'На этом языке нет текста компании для этого шаблона. Отправляется текст платформы.',
    languagesWithText: 'Свой текст компании есть на языках:',
    unsavedTitle: 'Текст не сохранён',
    unsavedText: 'Смена языка потеряет несохранённый текст.',
    changeLanguage: 'Сменить язык',
    keepEditing: 'Продолжить редактирование',
    colTemplate: 'Шаблон',
    colState: 'Состояние',
    localeEn: 'Английский',
    localeRu: 'Русский',
    localeKk: 'Казахский',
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
    noText: 'Бұл тілде осы үлгі үшін компанияның өз мәтіні жоқ. Платформа мәтіні жіберіледі.',
    languagesWithText: 'Компанияның өз мәтіні мына тілдерде бар:',
    unsavedTitle: 'Мәтін сақталмаған',
    unsavedText: 'Тілді ауыстырсаңыз, сақталмаған мәтін жоғалады.',
    changeLanguage: 'Тілді ауыстыру',
    keepEditing: 'Әзгертуді жалғастыру',
    colTemplate: 'Үлгі',
    colState: 'Күйі',
    localeEn: 'Ағылшынша',
    localeRu: 'Орысша',
    localeKk: 'Қазақша',
  },
}
