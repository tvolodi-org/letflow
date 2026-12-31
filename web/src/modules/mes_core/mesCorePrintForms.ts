/** The official print forms of the module, as the Official forms admin screen lists them. The code and the name follow
 *  priv/print_forms/messages.json (`<form>.form_code`, `<form>.title`); a form with no ministry form code shows the
 *  platform's own short code, the same in every language. The kk wording of several forms is a machine draft. */
import type { ModulePrintForms } from '@/modules/types'

export const mesCorePrintForms: ModulePrintForms = {
  order: 40,
  label: { en: 'MES', ru: 'MES', kk: 'MES' },
  forms: [
    {
      id: 'mes_batch_report',
      code: { en: 'MES-BATCH-REPORT', ru: 'MES-BATCH-REPORT', kk: 'MES-BATCH-REPORT' },
      name: { en: 'Batch report', ru: 'Отчёт о партии', kk: 'Партия бойынша есеп' },
    },
    {
      id: 'mes_certificate',
      code: { en: 'MES-CERTIFICATE', ru: 'MES-CERTIFICATE', kk: 'MES-CERTIFICATE' },
      name: { en: 'Certificate of quality', ru: 'Сертификат качества партии', kk: 'Партия сапасының сертификаты' },
    },
  ],
}
