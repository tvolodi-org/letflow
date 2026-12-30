/** Harness screens of a form printed from a Word template with the Word-to-PDF converter on (T-5472): the
 *  converter busy, a document that cannot be a PDF, the warning of an outdated own template over the PDF, and
 *  a direct print button after a failed conversion. Invented documents only; no request leaves the browser. */
import { useEffect, type ReactElement } from 'react'
import { IntlProvider } from 'react-intl'
import { PageHeader } from '@/components/ui/PageHeader'
import { PrintAction, type PrintDocument } from '@/components/ui/PrintPreviewDialog'
import { HrIntlProvider, hrMessages } from '@/modules/hr/hrMessages'
import { HrPrintMenu } from '@/modules/hr/HrPrintMenu'
import type { HarnessLang, HarnessScreen } from '../types'

/** Chooses the document in the open menu, then fires the load event of the frame (the screenshot tool does
 *  not wait for it). */
function Choose(): null {
  useEffect(() => {
    document.querySelector<HTMLElement>('[data-testid="print-action-hr_contract"]')?.click()
    const timer = setInterval(() => {
      const frame = document.querySelector<HTMLIFrameElement>('[data-testid="print-action-preview"]')
      if (frame === null) return
      clearInterval(timer)
      frame.dispatchEvent(new Event('load'))
    }, 50)
    return () => clearInterval(timer)
  }, [])
  return null
}

function contract(lang: HarnessLang, fetch: PrintDocument['fetch']): PrintDocument {
  const name = (hrMessages[lang] as Record<string, string>)['hr.print.form.contract']!
  return { id: 'hr_contract', name, formats: ['pdf', 'docx'], locales: ['ru', 'kk'], fetch }
}

function page(body: ReactElement): ReactElement {
  return (
    <IntlProvider locale="en" messages={{}}>
      <>
        <PageHeader eyebrow="HR" title="Employee card" lede="The print action of a screen." />
        <div className="lf-form__actions">{body}</div>
      </>
    </IntlProvider>
  )
}

function dialog(name: string, fetch: PrintDocument['fetch']): HarnessScreen {
  return {
    name,
    routes: [],
    render: ({ lang }) =>
      page(
        <>
          <PrintAction label="Print" testId="print-action" documents={[contract(lang, fetch)]} defaultLocale="ru" initialOpen />
          <Choose />
        </>,
      ),
  }
}

const refuse = (detail: string) => async () => {
  throw Object.assign(new Error('422'), { details: { detail } })
}

export const printPdfConverterScreens: HarnessScreen[] = [
  dialog('print-pdf-busy', refuse('pdf_busy')),
  dialog('print-pdf-cannot', refuse('pdf_not_possible')),
  dialog('print-pdf-outdated', async () => ({
    blob: new Blob(['%PDF-1.4\n%%EOF\n'], { type: 'application/pdf' }),
    contentDisposition: 'attachment; filename="hr_contract.pdf"',
    headers: new Headers({ 'x-letflow-template-layout': 'standard-fallback' }),
  })),
  {
    name: 'print-pdf-direct',
    routes: [],
    render: () =>
      page(
        <HrIntlProvider>
          <HrPrintMenu
            label="PDF / Word"
            testId="hr-print"
            groups={[{ id: 'order' }]}
            busy={false}
            onPick={() => undefined}
            wordOnly={{ save: () => undefined, messageId: 'print.pdf.unavailable' }}
          />
        </HrIntlProvider>,
      ),
  },
]
