/** Catalog for the strings that form components own (en, ru, kk). Callers may override via props. */
import type { EntitiesUiLocale } from '@/i18n/entitiesMessages'
import { useUiLocale } from '@/i18n/uiLocaleStore'

export const formMessages: Record<
  EntitiesUiLocale,
  { optional: string; permanent: string; dirty: string; clean: string; saving: string }
> = {
  en: { optional: 'optional', permanent: 'Cannot be changed after saving', dirty: 'Unsaved changes', clean: 'No unsaved changes', saving: 'Saving…' },
  ru: { optional: 'необязательно', permanent: 'Нельзя изменить после сохранения', dirty: 'Есть несохранённые изменения', clean: 'Нет несохранённых изменений', saving: 'Сохранение…' },
  kk: { optional: 'міндетті емес', permanent: 'Сақтағаннан кейін өзгертуге болмайды', dirty: 'Сақталмаған өзгерістер бар', clean: 'Сақталмаған өзгерістер жоқ', saving: 'Сақталуда…' },
}

export function useFormMessages(locale?: EntitiesUiLocale) {
  const current = useUiLocale()
  return formMessages[locale ?? current]
}
