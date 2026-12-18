/** The words of the module's menu items in en, ru and kk, keyed by the route. The ru and kk words are a machine
 *  draft: docs/design-system/language-switch.md lists them for a native check. */
import type { ModuleWords } from '@/modules/types'

export const examNavLabels: ModuleWords = {
  en: {
    '/exam': 'Exams',
    '/admin/questions': 'Question Bank',
    '/exam/grading': 'Grading',
  },
  ru: {
    '/exam': 'Экзамены',
    '/admin/questions': 'Банк вопросов',
    '/exam/grading': 'Оценивание',
  },
  kk: {
    '/exam': 'Емтихандар',
    '/admin/questions': 'Сұрақтар банкі',
    '/exam/grading': 'Бағалау',
  },
}
