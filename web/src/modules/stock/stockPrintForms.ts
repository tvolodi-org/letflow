/** The official print forms of the module, as the Official forms admin screen lists them. The code and the name follow
 *  priv/print_forms/messages.json (`<form>.form_code`, `<form>.title`); a form with no ministry form code shows the
 *  platform's own short code, the same in every language. The kk wording of several forms is a machine draft. */
import type { ModulePrintForms } from '@/modules/types'

export const stockPrintForms: ModulePrintForms = {
  order: 20,
  label: { en: 'Stock', ru: 'Запасы', kk: 'Қорлар' },
  forms: [
    {
      id: 'inv10',
      code: { en: 'Inv-10', ru: 'Инв-10', kk: 'Түг-10' },
      name: { en: 'Inventory list of stock', ru: 'Инвентаризационная опись запасов', kk: 'Қорларды түгендеу тізімдемесі' },
    },
    {
      id: 'inv18',
      code: { en: 'Inv-18', ru: 'Инв-18', kk: 'Түг-18' },
      name: { en: 'Count results comparison sheet', ru: 'Сличительная ведомость результатов инвентаризации запасов', kk: 'Қорларды түгендеу нәтижелерінің салыстыру ведомосі' },
    },
    {
      id: 'z1',
      code: { en: 'Z-1', ru: 'З-1', kk: 'Қ-1' },
      name: { en: 'Stock receipt order', ru: 'Приходный ордер запасов', kk: 'Қорлардың кіріс ордері' },
    },
    {
      id: 'z2',
      code: { en: 'Z-2', ru: 'З-2', kk: 'Қ-2' },
      name: { en: 'Stock issue note', ru: 'Накладная на отпуск запасов на сторону', kk: 'Қорларды шетке беруге арналған жүкқұжат' },
    },
    {
      id: 'z3',
      code: { en: 'Z-3', ru: 'З-3', kk: 'Қ-3' },
      name: { en: 'Stock record card', ru: 'Карточка учета запасов', kk: 'Қорларды есепке алу карточкасы' },
    },
    {
      id: 'z5',
      code: { en: 'Z-5', ru: 'З-5', kk: 'Қ-5' },
      name: { en: 'Internal stock transfer note', ru: 'Накладная на внутреннее перемещение запасов', kk: 'Қорларды ішкі ауыстыруға арналған жүкқұжат' },
    },
    {
      id: 'z6',
      code: { en: 'Z-6', ru: 'З-6', kk: 'Қ-6' },
      name: { en: 'Stock write-off act', ru: 'Акт списания запасов', kk: 'Қорларды есептен шығару актісі' },
    },
    {
      id: 'z7',
      code: { en: 'Z-7', ru: 'З-7', kk: 'Қ-7' },
      name: { en: 'Stock balance sheet', ru: 'Ведомость учета остатков запасов на складе', kk: 'Қоймадағы қорлардың қалдықтарын есепке алу тізімдемесі' },
    },
    {
      id: 'stock_act_transfer',
      code: { en: 'ACT-TRANSFER', ru: 'ACT-TRANSFER', kk: 'ACT-TRANSFER' },
      name: { en: 'Act of transfer', ru: 'Акт перемещения', kk: 'Орнын ауыстыру актісі' },
    },
    {
      id: 'stock_act_hand_over',
      code: { en: 'ACT-HAND-OVER', ru: 'ACT-HAND-OVER', kk: 'ACT-HAND-OVER' },
      name: { en: 'Act of hand over', ru: 'Акт передачи', kk: 'Тапсыру актісі' },
    },
    {
      id: 'stock_act_return',
      code: { en: 'ACT-RETURN', ru: 'ACT-RETURN', kk: 'ACT-RETURN' },
      name: { en: 'Act of return', ru: 'Акт возврата', kk: 'Қайтару актісі' },
    },
  ],
}
