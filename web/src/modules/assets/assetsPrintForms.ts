/** The official print forms of the module, as the Official forms admin screen lists them. The code and the name follow
 *  priv/print_forms/messages.json (`<form>.form_code`, `<form>.title`); a form with no ministry form code shows the
 *  platform's own short code, the same in every language. The kk wording of several forms is a machine draft. */
import type { ModulePrintForms } from '@/modules/types'

export const assetsPrintForms: ModulePrintForms = {
  order: 10,
  label: { en: 'Assets', ru: 'Активы', kk: 'Активтер' },
  forms: [
    {
      id: 'da1',
      code: { en: 'DA-1', ru: 'ДА-1', kk: 'ҰМА-1' },
      name: { en: 'Acceptance and transfer of long-term assets', ru: 'Акт приемки-передачи долгосрочных активов', kk: 'Ұзақ мерзімді активтерді қабылдап алу-беру актісі' },
    },
    {
      id: 'da2',
      code: { en: 'DA-2', ru: 'ДА-2', kk: 'ҰМА-2' },
      name: { en: 'Inventory card of a long-term asset', ru: 'Инвентарная карточка учета долгосрочных активов', kk: 'Ұзақ мерзімді активтерді есепке алудың түгендеу карточкасы' },
    },
    {
      id: 'da3',
      code: { en: 'DA-3', ru: 'ДА-3', kk: 'ҰМА-3' },
      name: { en: 'Disposal (write-off) of long-term assets', ru: 'Акт на выбытие (списание) долгосрочных активов', kk: 'Ұзақ мерзімді активтерді істен шығару (есептен шығару) актісі' },
    },
    {
      id: 'da4',
      code: { en: 'DA-4', ru: 'ДА-4', kk: 'ҰМА-4' },
      name: { en: 'Internal transfer of long-term assets', ru: 'Накладная на внутреннее перемещение долгосрочных активов', kk: 'Ұзақ мерзімді активтерді ішкі өткізуге берілетін жүкқұжат' },
    },
    {
      id: 'inv8',
      code: { en: 'Inv-8', ru: 'Инв-8', kk: 'Түг-8' },
      name: { en: 'Inventory list of long-term assets', ru: 'Инвентаризационная опись долгосрочных активов', kk: 'Ұзақ мерзімді активтерді түгендеу тізімдемесі' },
    },
    {
      id: 'asset_act_commission',
      code: { en: 'ACT-COMMISSION', ru: 'ACT-COMMISSION', kk: 'ACT-COMMISSION' },
      name: { en: 'Act of commissioning', ru: 'Акт ввода в эксплуатацию', kk: 'Пайдалануға беру актісі' },
    },
    {
      id: 'asset_act_change',
      code: { en: 'ACT-CHANGE', ru: 'ACT-CHANGE', kk: 'ACT-CHANGE' },
      name: { en: 'Act of change of holder', ru: 'Акт смены держателя', kk: 'Ұстаушыны ауыстыру актісі' },
    },
    {
      id: 'asset_act_handover',
      code: { en: 'ACT-HANDOVER', ru: 'ACT-HANDOVER', kk: 'ACT-HANDOVER' },
      name: { en: 'Act of hand over', ru: 'Акт передачи', kk: 'Тапсыру актісі' },
    },
    {
      id: 'asset_act_writeoff',
      code: { en: 'ACT-WRITEOFF', ru: 'ACT-WRITEOFF', kk: 'ACT-WRITEOFF' },
      name: { en: 'Act of write-off', ru: 'Акт списания', kk: 'Есептен шығару актісі' },
    },
  ],
}
