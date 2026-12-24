/** Texts of the Appearance settings page, per UI language (T-5192, GUI audit F31). Local on purpose: the page has
 *  no IntlProvider (same shape as groupsMessages.ts). The shared word of the screen (Save) is NOT here: the page
 *  reads it from the glossary (web/src/i18n/glossary.ts). The kk texts are machine drafts until the owner's native
 *  check (docs/assets/i18n-gaps.md). */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface AppearanceSettingsMessages {
  title: string
  primaryColour: string
  /** The title of the swatch of the colour that is in effect now. */
  currentColour: string
  saving: string
  /** The confirmation under the title. */
  saved: string
  /** The toast of the same save. */
  savedToast: string
}

export const appearanceSettingsMessages: Record<UiLocale, AppearanceSettingsMessages> = {
  en: {
    title: 'Appearance',
    primaryColour: 'Primary brand colour',
    currentColour: 'Currently applied colour',
    saving: 'Saving…',
    saved: 'Appearance settings saved. The new colour is applied on this screen.',
    savedToast: 'Appearance settings saved.',
  },
  ru: {
    title: 'Оформление',
    primaryColour: 'Основной цвет бренда',
    currentColour: 'Применённый сейчас цвет',
    saving: 'Сохранение…',
    saved: 'Настройки оформления сохранены. Новый цвет применён на этом экране.',
    savedToast: 'Настройки оформления сохранены.',
  },
  kk: {
    title: 'Безендіру',
    primaryColour: 'Негізгі бренд түсі',
    currentColour: 'Қолданылып отырған түс',
    saving: 'Сақталуда…',
    saved: 'Безендіру параметрлері сақталды. Жаңа түс осы экранда қолданылды.',
    savedToast: 'Безендіру параметрлері сақталды.',
  },
}
