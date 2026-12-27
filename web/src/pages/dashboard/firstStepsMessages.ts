/** Words of the first-steps checklist of the home screen (REQ-958), per UI language.
 *  The steps carry the words of the screens they link to. The kk values are a machine draft for a native check
 *  (the rule of the shared words files, see the note of catalog-completeness.test.ts); the contested terms
 *  (company, place, item) are not in docs/glossary-ui.md, so no new word of them is invented here. */
import type { UiLocale } from '@/i18n/uiLocaleStore'

export interface FirstStepsMessages {
  title: string
  stepLegalEntity: string
  stepSite: string
  stepUnit: string
  stepPosition: string
  stepEmployee: string
  stepLocation: string
  stepLink: string
  stepUom: string
  stepItem: string
  done: string
  next: string
  notDone: string
  unknown: string
  adminOnly: string
  optional: string
  hide: string
  show: string
  goal: string
  collapsed: string
}

export const firstStepsMessages: Record<UiLocale, FirstStepsMessages> = {
  en: {
    title: 'First steps',
    stepLegalEntity: 'Legal companies',
    stepSite: 'Sites',
    stepUnit: 'Departments',
    stepPosition: 'Positions',
    stepEmployee: 'Employees',
    stepLocation: 'Locations',
    stepLink: 'Location links',
    stepUom: 'Units of measure',
    stepItem: 'Items',
    done: 'Done',
    next: 'Next step',
    notDone: 'Not done',
    unknown: 'Could not be read',
    adminOnly: 'Only the administrator can create this',
    optional: 'Optional',
    hide: 'Hide',
    show: 'Show',
    goal: 'Your first stock document',
    collapsed: 'All the required steps are done. Create your first stock document.',
  },
  ru: {
    title: 'Первые шаги',
    stepLegalEntity: 'Юридические лица',
    stepSite: 'Площадки',
    stepUnit: 'Подразделения',
    stepPosition: 'Должности',
    stepEmployee: 'Сотрудники',
    stepLocation: 'Места хранения',
    stepLink: 'Связи мест',
    stepUom: 'Единицы измерения',
    stepItem: 'Номенклатура',
    done: 'Готово',
    next: 'Следующий шаг',
    notDone: 'Не сделано',
    unknown: 'Не удалось прочитать',
    adminOnly: 'Создать может только администратор',
    optional: 'Необязательно',
    hide: 'Скрыть',
    show: 'Показать',
    goal: 'Ваш первый складской документ',
    collapsed: 'Все обязательные шаги выполнены. Создайте первый складской документ.',
  },
  kk: {
    title: 'Бірінші қадамдар',
    stepLegalEntity: 'Заңды тұлғалар',
    stepSite: 'Алаңдар',
    stepUnit: 'Бөлімшелер',
    stepPosition: 'Лауазымдар',
    stepEmployee: 'Қызметкерлер',
    stepLocation: 'Орындар',
    stepLink: 'Орын байланыстары',
    stepUom: 'Өлшем бірліктері',
    stepItem: 'Номенклатура',
    done: 'Дайын',
    next: 'Келесі қадам',
    notDone: 'Жасалмаған',
    unknown: 'Оқу мүмкін болмады',
    adminOnly: 'Мұны тек әкімші жасай алады',
    optional: 'Міндетті емес',
    hide: 'Жасыру',
    show: 'Көрсету',
    goal: 'Бірінші қойма құжатыңыз',
    collapsed: 'Барлық міндетті қадамдар орындалды. Бірінші қойма құжатын жасаңыз.',
  },
}
