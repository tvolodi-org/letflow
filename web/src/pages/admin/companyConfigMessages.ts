/** companyConfigMessages — strings of the logo and configuration-bundle sections (T-3814; en, ru, kk). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface CompanyConfigCatalog {
  logoTitle: string
  logoLede: string
  logoPick: string
  logoUpload: string
  logoRemove: string
  logoUploaded: string
  logoRemoved: string
  logoBadType: string
  logoTooBig: string
  logoNotAvailable: string
  logoError: string
  bundleTitle: string
  bundleLede: string
  bundleExport: string
  bundleExported: string
  bundleExportError: string
  bundlePick: string
  bundleImport: string
  bundleImported: string
  bundleBadFile: string
  bundleTooBig: string
  bundleError: string
}

export const companyConfigMessages: Record<UiLocale, CompanyConfigCatalog> = {
  en: {
    logoTitle: 'Company logo',
    logoLede: 'PNG, JPEG or WebP, up to 512 KB. Replacing the logo overwrites the current one.',
    logoPick: 'Logo file',
    logoUpload: 'Upload logo',
    logoRemove: 'Remove logo',
    logoUploaded: 'Logo uploaded.',
    logoRemoved: 'Logo removed.',
    logoBadType: 'Choose a PNG, JPEG or WebP image.',
    logoTooBig: 'The image is larger than 512 KB.',
    logoNotAvailable: 'The company logo is not enabled on this installation.',
    logoError: 'Could not change the logo.',
    bundleTitle: 'Company configuration bundle',
    bundleLede:
      'Export the settings, module settings, label overrides and notification templates as one file, and import such a file into this or another company.',
    bundleExport: 'Export configuration',
    bundleExported: 'Configuration exported.',
    bundleExportError: 'Could not export the configuration.',
    bundlePick: 'Configuration file (JSON)',
    bundleImport: 'Import configuration',
    bundleImported: 'Configuration imported.',
    bundleBadFile: 'The file is not a configuration bundle (a JSON object).',
    bundleTooBig: 'The file is larger than 1 MB.',
    bundleError: 'Could not import the configuration.',
  },
  ru: {
    logoTitle: 'Логотип организации',
    logoLede: 'PNG, JPEG или WebP, до 512 КБ. Новый логотип заменяет текущий.',
    logoPick: 'Файл логотипа',
    logoUpload: 'Загрузить логотип',
    logoRemove: 'Удалить логотип',
    logoUploaded: 'Логотип загружен.',
    logoRemoved: 'Логотип удалён.',
    logoBadType: 'Выберите изображение PNG, JPEG или WebP.',
    logoTooBig: 'Изображение больше 512 КБ.',
    logoNotAvailable: 'Логотип организации не включён в этой установке.',
    logoError: 'Не удалось изменить логотип.',
    bundleTitle: 'Пакет настроек организации',
    bundleLede:
      'Выгрузите настройки, настройки модулей, переопределения подписей и шаблоны уведомлений одним файлом и загрузите такой файл в эту или другую организацию.',
    bundleExport: 'Выгрузить настройки',
    bundleExported: 'Настройки выгружены.',
    bundleExportError: 'Не удалось выгрузить настройки.',
    bundlePick: 'Файл настроек (JSON)',
    bundleImport: 'Загрузить настройки',
    bundleImported: 'Настройки загружены.',
    bundleBadFile: 'Файл не является пакетом настроек (объект JSON).',
    bundleTooBig: 'Файл больше 1 МБ.',
    bundleError: 'Не удалось загрузить настройки.',
  },
  kk: {
    logoTitle: 'Ұйым логотипі',
    logoLede: 'PNG, JPEG немесе WebP, 512 КБ дейін. Жаңа логотип ағымдағысын ауыстырады.',
    logoPick: 'Логотип файлы',
    logoUpload: 'Логотипті жүктеу',
    logoRemove: 'Логотипті жою',
    logoUploaded: 'Логотип жүктелді.',
    logoRemoved: 'Логотип жойылды.',
    logoBadType: 'PNG, JPEG немесе WebP кескінін таңдаңыз.',
    logoTooBig: 'Кескін 512 КБ-тан үлкен.',
    logoNotAvailable: 'Ұйым логотипі бұл орнатуда қосылмаған.',
    logoError: 'Логотипті өзгерту мүмкін болмады.',
    bundleTitle: 'Ұйым баптауларының пакеті',
    bundleLede:
      'Баптауларды, модуль баптауларын, жапсырма ауыстыруларын және хабарландыру үлгілерін бір файл етіп шығарып, осы немесе басқа ұйымға жүктеңіз.',
    bundleExport: 'Баптауларды шығару',
    bundleExported: 'Баптаулар шығарылды.',
    bundleExportError: 'Баптауларды шығару мүмкін болмады.',
    bundlePick: 'Баптаулар файлы (JSON)',
    bundleImport: 'Баптауларды жүктеу',
    bundleImported: 'Баптаулар жүктелді.',
    bundleBadFile: 'Файл баптаулар пакеті емес (JSON нысаны).',
    bundleTooBig: 'Файл 1 МБ-тан үлкен.',
    bundleError: 'Баптауларды жүктеу мүмкін болмады.',
  },
}
