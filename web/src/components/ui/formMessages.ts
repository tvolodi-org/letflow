/** Catalog for the strings that form components own (en, ru, kk). Callers may override via props. */
import type { EntitiesUiLocale } from '@/i18n/entitiesMessages'
import { useUiLocale } from '@/i18n/uiLocaleStore'

export const formMessages: Record<
  EntitiesUiLocale,
  {
    optional: string
    permanent: string
    dirty: string
    clean: string
    saving: string
    /** The word of the required state: it stands beside the mark of a required field (REQ-961). */
    required: string
    /** The reason of a required field that holds no value: the label of the field stands in front of it. */
    requiredReason: string
    /** The reason of a required field whose length the field itself limits: the limit of the field stands in
     *  it, so the error says what is allowed (T-5435). */
    requiredReasonLimit: string
    /** The title of the summary of a long form: the count of the wrong fields stands in it. */
    summaryTitle: string
  }
> = {
  en: { optional: 'optional', permanent: 'Cannot be changed after saving', dirty: 'Unsaved changes', clean: 'No unsaved changes', saving: 'Saving…', required: 'required', requiredReason: 'enter a value', requiredReasonLimit: 'enter 1 to {max} characters', summaryTitle: 'Fix {n} fields to save' },
  ru: { optional: 'необязательно', permanent: 'Нельзя изменить после сохранения', dirty: 'Есть несохранённые изменения', clean: 'Нет несохранённых изменений', saving: 'Сохранение…', required: 'обязательно', requiredReason: 'введите значение', requiredReasonLimit: 'введите от 1 до {max} символов', summaryTitle: 'Исправьте {n} полей, чтобы сохранить' },
  kk: { optional: 'міндетті емес', permanent: 'Сақтағаннан кейін өзгертуге болмайды', dirty: 'Сақталмаған өзгерістер бар', clean: 'Сақталмаған өзгерістер жоқ', saving: 'Сақталуда…', required: 'міндетті', requiredReason: 'мән енгізіңіз', requiredReasonLimit: '1-ден {max} символға дейін енгізіңіз', summaryTitle: 'Сақтау үшін {n} өрісті түзетіңіз' },
}

export function useFormMessages(locale?: EntitiesUiLocale) {
  const current = useUiLocale()
  return formMessages[locale ?? current]
}

/** The title of the summary of a form with wrong fields: the count stands in it (REQ-961). The three
 *  languages have one shape, so the count stands in the title of all of them. */
export function useSummaryTitle(count: number, locale?: EntitiesUiLocale): string {
  const msgs = useFormMessages(locale)
  return msgs.summaryTitle.replace('{n}', String(count))
}
