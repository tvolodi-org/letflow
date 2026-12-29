/** Text of the "platform unreachable" banner (T-5430), per UI language. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export const apiConnectivityMessages: Record<UiLocale, { unavailable: string }> = {
  en: { unavailable: 'Platform is currently unavailable — some actions may fail.' },
  ru: { unavailable: 'Платформа сейчас недоступна — некоторые действия могут не выполниться.' },
  kk: { unavailable: 'Платформа қазір қолжетімсіз — кейбір әрекеттер орындалмауы мүмкін.' },
}
