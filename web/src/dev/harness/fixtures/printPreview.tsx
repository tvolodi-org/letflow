/** Harness screens of the shared print action (REQ-938, T-5097): the menu of the document names and the
 *  preview dialog of the chosen document. Invented documents only; no request leaves the browser (the
 *  document reads a fake blob, as the module's own call does). */
import { useEffect, type ReactElement } from 'react'
import { IntlProvider } from 'react-intl'
import { PageHeader } from '@/components/ui/PageHeader'
import { PrintAction, type PrintDocument } from '@/components/ui/PrintPreviewDialog'
import type { HarnessScreen } from '../types'

const PDF = '%PDF-1.4\n% the harness preview\n%%EOF\n'

function doc(id: string, name: string, over: Partial<PrintDocument> = {}): PrintDocument {
  return {
    id,
    name,
    formats: ['pdf', 'docx'],
    locales: ['ru', 'kk'],
    fetch: async (format, locale) => ({
      blob: new Blob([PDF], {
        type: format === 'pdf' ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
      }),
      contentDisposition: `attachment; filename="${id}-${locale}.${format === 'pdf' ? 'pdf' : 'docx'}"`,
    }),
    ...over,
  }
}

const DOCUMENTS: PrintDocument[] = [
  doc('hr_app_hire', 'Hiring application'),
  doc('hr_contract', 'Labour contract'),
  doc('hr_statement', 'Tax-deduction statement'),
  doc('hr_pers_sheet', 'Personal sheet'),
  doc('hr_dismissal', 'Dismissal application'),
  doc('hr_probation', 'Notice of a negative probation result'),
  doc('hr_order', 'Order register'),
  doc('hr_timesheet', 'Timesheet of the month'),
  doc('hr_calendar', 'Working calendar'),
]

/** The dialog of the chosen document: the fixture opens it by choosing the name in the open menu. */
function ChooseDocument({ testId, documentId }: { testId: string; documentId: string }): null {
  useEffect(() => {
    document.querySelector<HTMLElement>(`[data-testid="${testId}-${documentId}"]`)?.click()
  }, [testId, documentId])
  return null
}

/** The browser fires the load event of the frame of the preview when the document is in it, and the print
 *  action waits for that event (the frame can print only what it shows). The screenshot tool does not wait
 *  for it, so the harness fires it once per frame: the capture shows the state a user sees. */
function FrameLoaded(): null {
  useEffect(() => {
    const timer = setInterval(() => {
      document.querySelectorAll<HTMLIFrameElement>('[data-testid="print-action-preview"]').forEach((frame) => {
        if (frame.dataset.harnessLoaded === '1') return
        frame.dataset.harnessLoaded = '1'
        frame.dispatchEvent(new Event('load'))
      })
    }, 50)
    return () => clearInterval(timer)
  }, [])
  return null
}

function screen(body: ReactElement): ReactElement {
  return (
    <IntlProvider locale="en" messages={{}}>
      <div className="lf-main">
        <main className="lf-content lf-content--fluid">
          <PageHeader
            eyebrow="HR"
            title="Employee card"
            lede="The print action of a screen: the names of the documents, then the preview."
          />
          {body}
        </main>
      </div>
    </IntlProvider>
  )
}

export const printPreviewScreens: HarnessScreen[] = [
  {
    name: 'print-action',
    routes: [],
    render: () =>
      screen(
        <div className="lf-form__actions">
          <PrintAction label="Print" testId="print-action" documents={DOCUMENTS} defaultLocale="ru" />
        </div>,
      ),
  },
  {
    name: 'print-action-menu',
    routes: [],
    render: () =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={DOCUMENTS}
            defaultLocale="ru"
            initialOpen
          />
        </div>,
      ),
  },
  {
    name: 'print-action-dialog',
    routes: [],
    render: () =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={DOCUMENTS}
            defaultLocale="ru"
            initialOpen
          />
          <ChooseDocument testId="print-action" documentId="hr_contract" />
          <FrameLoaded />
        </div>,
      ),
  },
  {
    name: 'print-action-word-only',
    routes: [],
    render: () =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={[doc('hr_contract', 'Labour contract', { formats: ['docx'] })]}
            defaultLocale="ru"
            initialOpen
          />
          <ChooseDocument testId="print-action" documentId="hr_contract" />
          <FrameLoaded />
        </div>,
      ),
  },
]
