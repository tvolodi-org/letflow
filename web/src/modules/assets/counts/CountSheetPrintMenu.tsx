/** CountSheetPrintMenu — REQ-822 (K7b), REQ-821. The one Print menu of a closed sheet: the official form Inv-8 (ru, kk)
 *  and the plain count sheet (ru, kk, en), through the print dialog every screen uses. */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { PrintAction, type PrintDocument } from '@/components/ui/PrintPreviewDialog'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { assetCountsApi } from './assetCounts.api'
import { sheetErrorId } from './countSheetModel'

export function CountSheetPrintMenu({ orderId }: { orderId: string }) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const locale = useUiLocale()
  const [errorId, setErrorId] = useState<string | undefined>(undefined)
  const documents: PrintDocument[] = [
    {
      id: 'inv8',
      name: t('assets.sheet.print.inv8'),
      formats: ['pdf', 'docx'],
      locales: ['ru', 'kk'],
      fetch: (format, lang) => assetCountsApi.printSheet(orderId, { form: 'inv8', format, lang }),
    },
    {
      id: 'sheet',
      name: t('assets.sheet.print.plain'),
      formats: ['pdf'],
      locales: ['ru', 'kk', 'en'],
      fetch: (_format, lang) => assetCountsApi.printSheet(orderId, { lang }),
    },
  ]
  return (
    <PrintAction
      label={t('assets.sheet.print.menu')}
      testId="count-print"
      menuAlign="start"
      documents={documents}
      defaultLocale={locale}
      errorId={errorId}
      onError={(err) => setErrorId(sheetErrorId(err))}
    />
  )
}
