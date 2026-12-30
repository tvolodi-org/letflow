/** Harness screens of the shared print action (REQ-938, T-5097): the menu of the document names and the
 *  preview dialog of the chosen document. Invented documents only; no request leaves the browser (the
 *  document reads a fake blob, as the module's own call does). */
import { useEffect, type ReactElement } from 'react'
import { IntlProvider } from 'react-intl'
import { PageHeader } from '@/components/ui/PageHeader'
import { ToastContainer } from '@/components/ui/Toast'
import { PrintAction, type PrintDocument } from '@/components/ui/PrintPreviewDialog'
import { hrMessages } from '@/modules/hr/hrMessages'
import { signerPrintNotice } from '@/modules/hr/HrSignerField'
import type { HarnessLang, HarnessScreen } from '../types'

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

/** A document the server refuses: the dialog shows the banner and the retry (the design system's rule 3). */
function refusingDoc(id: string, name: string): PrintDocument {
  return doc(id, name, {
    fetch: async () => {
      throw new Error('the print route refused')
    },
  })
}

/** A document the server is still sending: the read never ends, so the line that says that the preview is
 *  loading stays on the screen (in a browser the frame of a preview that arrived loads in a moment, so the
 *  loading state cannot be caught with a document that arrives). */
function pendingDoc(id: string, name: string): PrintDocument {
  return doc(id, name, {
    fetch: () => new Promise<{ blob: Blob; contentDisposition: string | null }>(() => undefined),
  })
}

/** The dialog of the chosen document: the fixture opens it by choosing the name in the open menu. */
function ChooseDocument({ testId, documentId }: { testId: string; documentId: string }): null {
  useEffect(() => {
    document.querySelector<HTMLElement>(`[data-testid="${testId}-${documentId}"]`)?.click()
  }, [testId, documentId])
  return null
}

/** Clicks "Save Word" once the preview is on the screen, so the capture shows the warning toast. */
function ClickSaveWord({ testId }: { testId: string }): null {
  useEffect(() => {
    const timer = setInterval(() => {
      const button = document.querySelector<HTMLElement>(`[data-testid="${testId}-save-word"]`)
      if (button === null) return
      clearInterval(timer)
      button.click()
    }, 30)
    return () => clearInterval(timer)
  }, [testId])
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

/** The HR warning of the signer as the card composes it from the header of the print (T-5366). */
function signerNotice(lang: HarnessLang): string | null {
  const words = hrMessages[lang] as Record<string, string>
  const t = (id: string, values?: Record<string, string>) =>
    (words[id] ?? id).replace('{date}', values?.date ?? '')
  return signerPrintNotice('period;expired=2026-01-05', t, lang)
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
  {
    // T-5464: the paper of this document holds both languages (the labour contract: one Word file
    // with a Kazakh and a Russian column), so the dialog asks no language and says so in one line.
    name: 'print-action-one-paper',
    routes: [],
    render: () =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={[
              doc('hr_contract', 'Labour contract', { formats: ['docx'], sharedLocales: ['ru', 'kk'] }),
            ]}
            defaultLocale="ru"
            initialOpen
          />
          <ChooseDocument testId="print-action" documentId="hr_contract" />
          <FrameLoaded />
        </div>,
      ),
  },
  {
    // The preview is being read: the line that says so is on the screen (the read of this document never
    // ends, so the state stays).
    name: 'print-action-loading',
    routes: [],
    render: () =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={[pendingDoc('hr_contract', 'Labour contract')]}
            defaultLocale="ru"
            initialOpen
          />
          <ChooseDocument testId="print-action" documentId="hr_contract" />
        </div>,
      ),
  },
  {
    // The server refused the read: the banner of the component and the retry are on the screen.
    name: 'print-action-refused',
    routes: [],
    render: () =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={[refusingDoc('hr_contract', 'Labour contract')]}
            defaultLocale="ru"
            initialOpen
          />
          <ChooseDocument testId="print-action" documentId="hr_contract" />
        </div>,
      ),
  },
  {
    // The PDF is refused because the company has its own template: the Word only state with its line.
    name: 'print-action-own-template',
    routes: [],
    render: ({ lang }) =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={[
              doc('hr_contract', (hrMessages[lang] as Record<string, string>)['hr.print.form.contract'], {
                fetch: async () => {
                  throw Object.assign(new Error('422'), { details: { detail: 'pdf_own_template' } })
                },
              }),
            ]}
            defaultLocale="ru"
            initialOpen
          />
          <ChooseDocument testId="print-action" documentId="hr_contract" />
          <FrameLoaded />
        </div>,
      ),
  },
  {
    // The Word answer says the standard layout was printed instead of the company's own template: the
    // warning toast after the save (REQ-944 part 6).
    name: 'print-action-word-fallback',
    routes: [],
    render: () =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={[
              doc('hr_contract', 'Labour contract', {
                fetch: async (format, locale) => ({
                  blob: new Blob([PDF], { type: 'application/pdf' }),
                  contentDisposition: `attachment; filename="hr_contract-${locale}.${format === 'pdf' ? 'pdf' : 'docx'}"`,
                  headers: new Headers(
                    format === 'pdf'
                      ? { 'x-letflow-own-template': 'outdated' }
                      : { 'x-letflow-template-layout': 'standard-fallback' },
                  ),
                }),
              }),
            ]}
            defaultLocale="ru"
            initialOpen
          />
          <ChooseDocument testId="print-action" documentId="hr_contract" />
          <FrameLoaded />
          <ClickSaveWord testId="print-action" />
          <ToastContainer />
        </div>,
      ),
  },
  {
    // T-5366: the print of a contract whose signer's period does not cover its date: the warning in
    // the dialog, over the preview.
    name: 'print-action-notice',
    routes: [],
    render: ({ lang }) =>
      screen(
        <div className="lf-form__actions">
          <PrintAction
            label="Print"
            testId="print-action"
            documents={[
              doc('hr_contract', (hrMessages[lang] as Record<string, string>)['hr.print.form.contract'], {
                fetch: async (format, locale) => ({
                  blob: new Blob([PDF], { type: 'application/pdf' }),
                  contentDisposition: `attachment; filename="hr_contract-${locale}.${format}"`,
                  notice: signerNotice(lang),
                }),
              }),
            ]}
            defaultLocale="ru"
            initialOpen
          />
          <ChooseDocument testId="print-action" documentId="hr_contract" />
          <FrameLoaded />
        </div>,
      ),
  },
]
