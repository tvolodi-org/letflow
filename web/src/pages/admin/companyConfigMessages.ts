/** companyConfigMessages — strings of the logo and configuration-bundle sections (T-3814; en, ru, kk). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface CompanyConfigCatalog {
  logoTitle: string
  logoLede: string
  logoPick: string
  logoInvalid: string
  logoLimits: string
  logoFirst: string
  logoRemoveTitle: string
  logoRemoveBody: string
  cancel: string
  logoUpload: string
  logoRemove: string
  logoUploaded: string
  logoRemoved: string
  logoNotAvailable: string
  logoError: string
  bundleTitle: string
  bundleLede: string
  bundleExport: string
  bundleExported: string
  bundleExportError: string
  bundlePick: string
  bundleInvalid: string
  bundleLimits: string
  bundleFirst: string
  bundleImportTitle: string
  bundleImportBody: string
  bundleImport: string
  bundleImported: string
  bundleBadFile: string
  bundleError: string
}

export const companyConfigMessages: Record<UiLocale, CompanyConfigCatalog> = {
  en: {
    logoTitle: 'Company logo',
    logoLede: 'PNG, JPEG or WebP, up to 512 KB. Replacing the logo overwrites the current one.',
    logoPick: 'Drop a logo image here',
    logoInvalid: 'Choose a PNG, JPEG or WebP image up to 512 KB.',
    logoLimits: 'PNG, JPEG, WebP · 512 KB',
    logoFirst: 'Choose a logo file first.',
    logoRemoveTitle: 'Remove the company logo?',
    logoRemoveBody: 'The company logo is removed from this company.',
    cancel: 'Cancel',
    logoUpload: 'Upload logo',
    logoRemove: 'Remove logo',
    logoUploaded: 'Logo uploaded.',
    logoRemoved: 'Logo removed.',
    logoNotAvailable: 'There is no company logo to remove, or the company logo is not enabled on this installation.',
    logoError: 'Could not change the logo.',
    bundleTitle: 'Company configuration bundle',
    bundleLede:
      'Export the settings, module settings, label overrides and notification templates as one file, and import such a file into this or another company.',
    bundleExport: 'Export configuration',
    bundleExported: 'Configuration exported.',
    bundleExportError: 'Could not export the configuration.',
    bundlePick: 'Drop a configuration file here',
    bundleInvalid: 'Choose a JSON file up to 1 MB.',
    bundleLimits: 'JSON · 1 MB',
    bundleFirst: 'Choose a configuration file first.',
    bundleImportTitle: 'Import the configuration?',
    bundleImportBody:
      'Importing merges the file into this company: the settings, module settings, label overrides and notification templates in the file are applied, and anything the file does not contain is kept as it is.',
    bundleImport: 'Import configuration',
    bundleImported: 'Configuration imported.',
    bundleBadFile: 'The file is not a configuration bundle (a JSON object).',
    bundleError: 'Could not import the configuration.',
  },
  ru: {
    logoTitle: 'Логотип организации',
    logoLede: 'PNG, JPEG или WebP, до 512 КБ. Новый логотип заменяет текущий.',
    logoPick: 'Перетащите сюда изображение логотипа',
    logoInvalid: 'Выберите изображение PNG, JPEG или WebP до 512 КБ.',
    logoLimits: 'PNG, JPEG, WebP · 512 КБ',
    logoFirst: 'Сначала выберите файл логотипа.',
    logoRemoveTitle: 'Удалить логотип организации?',
    logoRemoveBody: 'Логотип будет удалён из этой организации.',
    cancel: 'Отмена',
    logoUpload: 'Загрузить логотип',
    logoRemove: 'Удалить логотип',
    logoUploaded: 'Логотип загружен.',
    logoRemoved: 'Логотип удалён.',
    logoNotAvailable: 'Логотипа организации нет, либо логотип не включён в этой установке.',
    logoError: 'Не удалось изменить логотип.',
    bundleTitle: 'Пакет настроек организации',
    bundleLede:
      'Выгрузите настройки, настройки модулей, переопределения подписей и шаблоны уведомлений одним файлом и загрузите такой файл в эту или другую организацию.',
    bundleExport: 'Выгрузить настройки',
    bundleExported: 'Настройки выгружены.',
    bundleExportError: 'Не удалось выгрузить настройки.',
    bundlePick: 'Перетащите сюда файл настроек',
    bundleInvalid: 'Выберите файл JSON до 1 МБ.',
    bundleLimits: 'JSON · 1 МБ',
    bundleFirst: 'Сначала выберите файл настроек.',
    bundleImportTitle: 'Загрузить настройки?',
    bundleImportBody:
      'Загрузка объединит файл с настройками организации: настройки, настройки модулей, переопределения подписей и шаблоны уведомлений из файла будут применены, а то, чего в файле нет, останется без изменений.',
    bundleImport: 'Загрузить настройки',
    bundleImported: 'Настройки загружены.',
    bundleBadFile: 'Файл не является пакетом настроек (объект JSON).',
    bundleError: 'Не удалось загрузить настройки.',
  },
  kk: {
    logoTitle: 'Ұйым логотипі',
    logoLede: 'PNG, JPEG немесе WebP, 512 КБ дейін. Жаңа логотип ағымдағысын ауыстырады.',
    logoPick: 'Логотип кескінін осында тастаңыз',
    logoInvalid: '512 КБ дейінгі PNG, JPEG немесе WebP кескінін таңдаңыз.',
    logoLimits: 'PNG, JPEG, WebP · ең көбі 512 КБ',
    logoFirst: 'Алдымен логотип файлын таңдаңыз.',
    logoRemoveTitle: 'Ұйым логотипін жою керек пе?',
    logoRemoveBody: 'Логотип осы ұйымнан жойылады.',
    cancel: 'Бас тарту',
    logoUpload: 'Логотипті жүктеу',
    logoRemove: 'Логотипті жою',
    logoUploaded: 'Логотип жүктелді.',
    logoRemoved: 'Логотип жойылды.',
    logoNotAvailable: 'Ұйым логотипі жоқ немесе ол бұл орнатуда қосылмаған.',
    logoError: 'Логотипті өзгерту мүмкін болмады.',
    bundleTitle: 'Ұйым баптауларының пакеті',
    bundleLede:
      'Баптауларды, модуль баптауларын, жапсырма ауыстыруларын және хабарландыру үлгілерін бір файл етіп шығарып, осы немесе басқа ұйымға жүктеңіз.',
    bundleExport: 'Баптауларды шығару',
    bundleExported: 'Баптаулар шығарылды.',
    bundleExportError: 'Баптауларды шығару мүмкін болмады.',
    bundlePick: 'Баптаулар файлын осында тастаңыз',
    bundleInvalid: '1 МБ дейінгі JSON файлын таңдаңыз.',
    bundleLimits: 'JSON · ең көбі 1 МБ',
    bundleFirst: 'Алдымен баптаулар файлын таңдаңыз.',
    bundleImportTitle: 'Баптауларды жүктеу керек пе?',
    bundleImportBody:
      'Жүктеу файлды ұйым баптауларымен біріктіреді: файлдағы баптаулар, модуль баптаулары, жапсырма ауыстырулары және хабарландыру үлгілері қолданылады, ал файлда жоқ нәрсе өзгеріссіз қалады.',
    bundleImport: 'Баптауларды жүктеу',
    bundleImported: 'Баптаулар жүктелді.',
    bundleBadFile: 'Файл баптаулар пакеті емес (JSON нысаны).',
    bundleError: 'Баптауларды жүктеу мүмкін болмады.',
  },
}
