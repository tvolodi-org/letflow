/** Texts of the form field factory, per UI language (T-5196, GUI audit F31). Local on purpose: the factory has no
 *  IntlProvider. The kk text is a machine draft until the owner's native check. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface FieldFactoryMessages {
  selectOption: string
}

export const fieldFactoryMessages: Record<UiLocale, FieldFactoryMessages> = {
  en: { selectOption: 'Select option' },
  ru: { selectOption: 'Выберите значение' },
  kk: { selectOption: 'Мәнді таңдаңыз' },
}
