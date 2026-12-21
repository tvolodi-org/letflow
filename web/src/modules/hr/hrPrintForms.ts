/** The official print forms of the module, as the Official forms admin screen lists them. The code and the name follow
 *  priv/print_forms/messages.json (`<form>.form_code`, `<form>.title`); a form with no ministry form code shows the
 *  platform's own short code, the same in every language. The kk wording of several forms is a machine draft. */
import type { ModulePrintForms } from '@/modules/types'

export const hrPrintForms: ModulePrintForms = {
  order: 30,
  label: { en: 'HR', ru: 'Кадры', kk: 'Кадрлар' },
  forms: [
    {
      id: 'hr_app_dismissal',
      code: { en: 'HR-APP-DISMISSAL', ru: 'HR-APP-DISMISSAL', kk: 'HR-APP-DISMISSAL' },
      name: { en: 'Application for dismissal', ru: 'Заявление о расторжении трудового договора', kk: 'Еңбек шартын бұзу туралы өтініш' },
    },
    {
      id: 'hr_app_hire',
      code: { en: 'HR-APP-HIRE', ru: 'HR-APP-HIRE', kk: 'HR-APP-HIRE' },
      name: { en: 'Application for employment', ru: 'Заявление о приеме на работу', kk: 'Жұмысқа қабылдау туралы өтініш' },
    },
    {
      id: 'hr_app_leave',
      code: { en: 'HR-APP-LEAVE', ru: 'HR-APP-LEAVE', kk: 'HR-APP-LEAVE' },
      name: { en: 'Application for leave', ru: 'Заявление о предоставлении отпуска', kk: 'Еңбек демалысын беру туралы өтініш' },
    },
    {
      id: 'hr_contract',
      code: { en: 'HR-CONTRACT', ru: 'HR-CONTRACT', kk: 'HR-CONTRACT' },
      name: { en: 'Labour contract', ru: 'Трудовой договор', kk: 'Еңбек шарттасы' },
    },
    {
      id: 'hr_notice_dismissal',
      code: { en: 'HR-NOTICE-DISMISSAL', ru: 'HR-NOTICE-DISMISSAL', kk: 'HR-NOTICE-DISMISSAL' },
      name: { en: 'Notice of a negative probation result', ru: 'Уведомление об отрицательном результате испытательного срока', kk: 'Сынақ мерзімінің теріс нәтижесі туралы хабарлама' },
    },
    {
      id: 'hr_order_bonus',
      code: { en: 'HR-BONUS', ru: 'HR-BONUS', kk: 'HR-BONUS' },
      name: { en: 'Order on the bonus of employees', ru: 'Приказ о премировании работников', kk: 'Жұмысшыларды мадақтау туралы бұйрық' },
    },
    {
      id: 'hr_order_business_trip',
      code: { en: 'HR-TRIP', ru: 'HR-TRIP', kk: 'HR-TRIP' },
      name: { en: 'Order on a business trip', ru: 'Приказ о командировке', kk: 'Іссапарға жіберу туралы бұйрық' },
    },
    {
      id: 'hr_order_cancel',
      code: { en: 'HR-CANCEL', ru: 'HR-CANCEL', kk: 'HR-CANCEL' },
      name: { en: 'Order on the cancellation of an order', ru: 'Приказ об отмене приказа', kk: 'Бұйрықты күшіне қолданбау туралы бұйрық' },
    },
    {
      id: 'hr_order_dismissal_agreement',
      code: { en: 'HR-ORDER-DISMISSAL-AGREEMENT', ru: 'HR-ORDER-DISMISSAL-AGREEMENT', kk: 'HR-ORDER-DISMISSAL-AGREEMENT' },
      name: { en: 'Order on dismissal by agreement of the parties', ru: 'Приказ о расторжении трудового договора по соглашению сторон', kk: 'Тараптардың келісімі бойынша еңбек шартын бұзу туралы бұйрық' },
    },
    {
      id: 'hr_order_dismissal_probation',
      code: { en: 'HR-ORDER-DISMISSAL-PROBATION', ru: 'HR-ORDER-DISMISSAL-PROBATION', kk: 'HR-ORDER-DISMISSAL-PROBATION' },
      name: { en: 'Order on dismissal for a negative probation result', ru: 'Приказ о расторжении трудового договора по итогам испытательного срока', kk: 'Сынақ мерзімінің қорытындысы бойынша еңбек шартын бұзу туралы бұйрық' },
    },
    {
      id: 'hr_order_hire',
      code: { en: 'HR-ORDER-HIRE', ru: 'HR-ORDER-HIRE', kk: 'HR-ORDER-HIRE' },
      name: { en: 'Order on employment', ru: 'Приказ о приеме на работу', kk: 'Жұмысқа қабылдау туралы бұйрық' },
    },
    {
      id: 'hr_order_leave',
      code: { en: 'HR-ORDER-LEAVE', ru: 'HR-ORDER-LEAVE', kk: 'HR-ORDER-LEAVE' },
      name: { en: 'Order on leave', ru: 'Приказ о предоставлении отпуска', kk: 'Отпуска беру туралы бұйрық' },
    },
    {
      id: 'hr_order_overtime',
      code: { en: 'HR-OVERTIME', ru: 'HR-OVERTIME', kk: 'HR-OVERTIME' },
      name: { en: 'Order on overtime work', ru: 'Приказ о сверхурочной работе', kk: 'Үстеме жұмысқа тарту туралы бұйрық' },
    },
    {
      id: 'hr_order_register',
      code: { en: 'HR-REGISTER', ru: 'HR-REGISTER', kk: 'HR-REGISTER' },
      name: { en: 'Register of orders', ru: 'Реестр приказов', kk: 'Бұйрықтар тізімі' },
    },
    {
      id: 'hr_order_transfer',
      code: { en: 'HR-TRANSFER', ru: 'HR-TRANSFER', kk: 'HR-TRANSFER' },
      name: { en: 'Order on the transfer of an employee', ru: 'Приказ о переводе работника', kk: 'Жұмысшыны ауыстыру туралы бұйрық' },
    },
    {
      id: 'hr_order_weekend_work',
      code: { en: 'HR-DAYOFF', ru: 'HR-DAYOFF', kk: 'HR-DAYOFF' },
      name: { en: 'Order on work on a day off or holiday', ru: 'Приказ о работе в выходной или праздничный день', kk: 'Демалыс немесе мереке күні жұмысқа тарту туралы бұйрық' },
    },
    {
      id: 'hr_pers_sheet',
      code: { en: 'HR-PERS-SHEET', ru: 'HR-PERS-SHEET', kk: 'HR-PERS-SHEET' },
      name: { en: 'Personal sheet', ru: 'Личный лист работника', kk: 'Жұмысшының жеке парағы' },
    },
    {
      id: 'hr_tax_ded',
      code: { en: 'HR-TAX-DED', ru: 'HR-TAX-DED', kk: 'HR-TAX-DED' },
      name: { en: 'Application for tax deductions', ru: 'Заявление о налоговых вычетах', kk: 'Салық шегерімі туралы өтініш' },
    },
    {
      id: 'hr_timesheet',
      platformRendered: true,
      code: { en: 'HR-TIMESHEET', ru: 'HR-TIMESHEET', kk: 'HR-TIMESHEET' },
      name: { en: 'Timesheet of working hours', ru: 'Табель учёта рабочего времени', kk: 'Жұмыс уақытын есепке алу табелі' },
    },
    {
      id: 'hr_working_calendar',
      code: { en: 'HR-CALENDAR', ru: 'HR-CALENDAR', kk: 'HR-CALENDAR' },
      name: { en: 'Working calendar', ru: 'Производственный календарь', kk: 'Өндірістік календарь' },
    },
  ],
}
