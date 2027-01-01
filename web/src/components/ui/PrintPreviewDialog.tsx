/** PrintPreviewDialog — the shared print action of a screen (REQ-938, T-5097).
 *
 *  ONE print action per screen, so that a document can be printed from the screen that owns it (the owner's
 *  checklist, `docs/design-system/owner-review-checklist.md`, item 12). The menu of a screen lists the NAMES
 *  of the printable documents only: no format and no language in an entry (the menu of today crosses a
 *  document with four choices). A long list is searchable. Choosing a name opens the dialog: the PREVIEW of
 *  that document in the chosen language and three actions -- save the previewed PDF, save the Word file (the
 *  SAME print route called again with format=docx) and the browser's print of the preview FRAME (no second
 *  request to the route and no download: the frame holds the bytes already read).
 *
 *  The preview is the PDF the print route answers (those routes answer a binary, never HTML), read through
 *  the module's own call (`web/src/api/client.ts::getBlob` behind the `fetch` of the document) and shown over
 *  an object URL that is revoked when the preview changes and when the dialog closes. The language select
 *  offers exactly the locales the document declares; a change re-reads the preview while the dialog stays
 *  open. The print action prints the FRAME of the preview (`contentWindow.print()`), not the page of the
 *  application behind the scrim, and it waits for the frame to have loaded. A document whose formats are the
 *  Word format alone has no preview (a browser cannot show a .docx): the dialog offers the save of the Word
 *  file, says in one line that the form prints as Word only, and has no print action. A preview refused with
 *  `pdf_own_template` (the company has its own template for this form in the chosen language) shows the same
 *  state with its own line: it is not an error, and a change of the language asks again. A PDF the
 *  Word-to-PDF converter did not make (T-5472: `pdf_busy`, `pdf_unavailable`, `pdf_not_possible`) is a
 *  warning line in the place of the preview, with the Word file as the main action; "try again" is offered
 *  where asking again can help, and nothing is asked again by itself.
 *
 *  The component holds NO permission and offers nothing outside `documents`: the caller decides which
 *  documents the screen has and what the refusals of the server say (`errorId`, `onError`). Its own words
 *  live in `printPreviewMessages.ts` (en/ru/kk); the name of a document comes from the catalogue of the
 *  module that owns it.
 *
 *  A refused read shows the banner of the module and a RETRY (the design system's rule 3: a load error
 *  carries a retry): the same document in the same language, read again. The refusal of the preview and
 *  the refusal of the Word save are two refusals -- one does not clear the other, and the line that says
 *  that the preview is loading belongs to the preview alone.
 *
 *  The modal is NOT `Dialog.tsx`: that one has one confirm and one cancel in its footer, and this dialog has
 *  three actions. It uses the rules of `useModalFocus.ts` (the focus trap, Escape, the focus back to the
 *  opener) and the markup of the platform dialog (the classes of `components.css`).
 */
import React, { useEffect, useId, useMemo, useRef, useState } from 'react'
import { createPortal } from 'react-dom'
import { useIntl } from 'react-intl'
import { ChevronDown, FileText, X } from 'lucide-react'
import { Banner } from './Banner'
import { Button } from './Button'
import { Field } from './Field'
import { usePhoneLayout } from './layout/usePhoneLayout'
import { PortalMenu } from './PortalMenu'
import { Select } from './Select'
import { usePrintPreviewMessage } from './printPreviewMessages'
import { useModalFocus } from './useModalFocus'
import { useObjectUrl } from '@/hooks/useObjectUrl'
import { UI_LOCALE_LABELS, getUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'
import { parseFilename } from '@/lib/parseFilename'
import { saveBlob } from '@/lib/saveBlob'
import { isPdfOwnTemplate, layoutNoticeText, pdfFailure, type PdfFailure } from '@/hooks/printLayoutNotice'
import { printMessage } from '@/i18n/printMessages'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { useToast } from '@/hooks/useToast'

/** The formats a document can be printed in. */
export type PrintFormat = 'pdf' | 'docx'

export interface PrintDocument {
  /** The id of the document; the test id of its menu entry carries it. */
  id: string
  /** The name of the document in the interface language (the catalogue of the module that owns it). */
  name: string
  /** The formats the document can be printed in. */
  formats: PrintFormat[]
  /** The locales the document has; the select offers exactly these. */
  locales: string[]
  /** The locales that come out of ONE and the same file (T-5464): the labour contract is one
   *  Word file with a Kazakh and a Russian column, so whatever language the caller asks for,
   *  the same paper comes out. When they cover every locale of the document, the dialog asks
   *  no language and says in one line that the paper is in both. The server says which
   *  locales share one file (`Letflow.Documents.PrintLanguages`); the dialog knows no form. */
  sharedLocales?: string[]
  /** Reads the file: the module's own call of the print route (the getBlob of the API client).
   *  Declared as a property, not as a method: the guard of the tree (`raw-fetch-outside-client`)
   *  refuses a raw fetch call outside `web/src/api/client.ts`, and this component calls no
   *  network at all -- it calls the caller. */
  fetch: (format: PrintFormat, locale: string) => Promise<PrintAnswer>
}

/** The answer of a print read. `headers` is optional: the Word answer carries
 *  `x-letflow-template-layout` (REQ-943 criterion 5). */
export interface PrintAnswer {
  blob: Blob
  contentDisposition: string | null
  headers?: Headers
  /** A warning of the module about the printed document: shown over the preview and at the Word save. */
  notice?: string | null
}

export interface PrintActionProps {
  /** The text of the trigger and the accessible name of the menu. */
  label: string
  /** Test id of the trigger; the entries of the menu get `${testId}-${document id}`. */
  testId: string
  /** The documents of the screen. */
  documents: PrintDocument[]
  /** The language the preview opens in when the document has it (the caller passes the UI language). */
  defaultLocale: string
  /** Above this many documents the menu shows a search field (8 by default). */
  searchThreshold?: number
  /** 'start' opens the menu to the right of the trigger (`PortalMenu`). */
  menuAlign?: 'start'
  /** True while a file is being fetched or saved. */
  busy?: boolean
  /** Message id: the whole button is disabled and this is why. */
  blockedReasonId?: string | null
  /** Message id of the refusal of the server, shown in the dialog (the module's own words). */
  errorId?: string
  /** Called with the refusal of the server; the caller may keep it in its own state. */
  onError?: (error: unknown) => void
  /** Harness only: the menu starts open (the screenshot tool cannot click). */
  initialOpen?: boolean
}

/** The node where it stands, or in the body of the document. */
function inBody(node: React.ReactElement, body: boolean): React.ReactNode {
  return body ? createPortal(node, document.body) : node
}

export function PrintAction(props: PrintActionProps): React.ReactElement {
  const {
    label,
    testId,
    documents,
    defaultLocale,
    searchThreshold = 8,
    busy = false,
    blockedReasonId = null,
    errorId,
    onError,
    initialOpen = false,
    menuAlign,
  } = props
  const intl = useIntl()
  const msg = usePrintPreviewMessage()
  const toast = useToast()
  const [open, setOpen] = useState(initialOpen)
  const [term, setTerm] = useState('')
  const [selected, setSelected] = useState<PrintDocument | null>(null)
  const [locale, setLocale] = useState(defaultLocale)
  const [preview, setPreview] = useState<PrintAnswer | null>(null)
  // The refusal of the PREVIEW (the read of the file) and the refusal of the SAVE of the Word file are
  // two refusals: one does not clear the other, and the loading line belongs to the preview alone.
  const [previewRefused, setPreviewRefused] = useState(false)
  const [saveRefused, setSaveRefused] = useState(false)
  // True when the PDF of this document and language is refused because the company has its own template.
  const [ownTemplate, setOwnTemplate] = useState(false)
  // Why the converter gave no PDF of this document and language (T-5472); null when it did not fail.
  const [pdfFailed, setPdfFailed] = useState<PdfFailure | null>(null)
  const uiLocale = useUiLocale()
  const phone = usePhoneLayout()
  const [saving, setSaving] = useState(false)
  // The number of the read of the preview: the retry of a refused preview asks for another one.
  const [attempt, setAttempt] = useState(0)
  // True once the frame of the preview has loaded: only then can it print what it shows.
  const [frameReady, setFrameReady] = useState(false)
  const root = useRef<HTMLDivElement | null>(null)
  const menu = useRef<HTMLDivElement | null>(null)
  const trigger = useRef<HTMLButtonElement | null>(null)
  const search = useRef<HTMLInputElement | null>(null)
  const dialog = useRef<HTMLDivElement | null>(null)
  const frame = useRef<HTMLIFrameElement | null>(null)
  const titleId = useId()
  const reasonDomId = useId()
  const onErrorRef = useRef(onError)
  onErrorRef.current = onError

  const blocked = Boolean(blockedReasonId)
  // What the dialog shows of the PDF: a document without one, or a PDF refused for the own template,
  // is the Word only state.
  const hasPdf = (selected?.formats.includes('pdf') ?? false) && !ownTemplate && pdfFailed === null
  // The outdated-own-template warning travels with a PDF preview as with the Word file (T-5472).
  const previewNotices = [layoutNoticeText(preview?.headers, uiLocale), preview?.notice].filter(
    (text): text is string => Boolean(text),
  )
  const hasDocx = selected?.formats.includes('docx') ?? false
  const previewUrl = useObjectUrl(preview?.blob ?? null)

  // A new preview is a new frame: the frame that can print is the one that has loaded.
  useEffect(() => {
    setFrameReady(false)
  }, [previewUrl])

  // The menu closes on a mousedown outside it (the trigger included).
  useEffect(() => {
    if (!open) return
    const away = (e: MouseEvent) => {
      const n = e.target as Node
      if (root.current != null && !root.current.contains(n) && !(menu.current?.contains(n) ?? false)) setOpen(false)
    }
    document.addEventListener('mousedown', away)
    return () => document.removeEventListener('mousedown', away)
  }, [open])

  // The menu takes the focus when it opens: the search field when the list is long, else the first entry.
  useEffect(() => {
    if (!open) return
    const first = search.current ?? menu.current?.querySelector<HTMLElement>('[role="menuitem"]')
    first?.focus()
  }, [open])

  // The preview of the chosen document in the chosen language. The old preview is dropped while the new one
  // is read, and its object URL is revoked with it.
  useEffect(() => {
    if (!selected) return
    setOwnTemplate(false)
    setPdfFailed(null)
    if (!selected.formats.includes('pdf')) {
      setPreview(null)
      setPreviewRefused(false)
      setSaveRefused(false)
      return
    }
    let cancelled = false
    setPreview(null)
    setPreviewRefused(false)
    setSaveRefused(false)
    const readFile = selected.fetch
    readFile('pdf', locale).then(
      (file) => {
        if (!cancelled) setPreview(file)
      },
      (err) => {
        if (cancelled) return
        if (isPdfOwnTemplate(err)) {
          setOwnTemplate(true)
          return
        }
        const failure = pdfFailure(err)
        if (failure !== null) {
          setPdfFailed(failure)
          return
        }
        setPreviewRefused(true)
        onErrorRef.current?.(err)
      },
    )
    return () => {
      cancelled = true
    }
  }, [selected, locale, attempt])

  const close = (): void => {
    setSelected(null)
    setPreview(null)
    setOwnTemplate(false)
    setPdfFailed(null)
    setPreviewRefused(false)
    setSaveRefused(false)
  }
  useModalFocus(dialog, { open: selected !== null, onClose: close, busy: saving })

  const searchable = documents.length > searchThreshold
  const filtered = useMemo(() => {
    const t = term.trim().toLowerCase()
    if (!t) return documents
    return documents.filter((d) => d.name.toLowerCase().includes(t))
  }, [documents, term])

  const pick = (doc: PrintDocument): void => {
    setOpen(false)
    setTerm('')
    setOwnTemplate(false)
    setPdfFailed(null)
    setPreviewRefused(false)
    setSaveRefused(false)
    // The opener of the dialog is the trigger: the focus comes back to it when the dialog closes.
    trigger.current?.focus()
    setSelected(doc)
    setLocale(doc.locales.includes(defaultLocale) ? defaultLocale : (doc.locales[0] ?? defaultLocale))
  }

  const onKeyDown = (e: React.KeyboardEvent) => {
    // On a phone the action is an item of the header's "⋯" menu (T-5637): Enter and Space on the menu of the
    // documents and in the dialog are theirs, not the item's (the item would press the trigger instead).
    if (phone && e.target !== trigger.current && (e.key === 'Enter' || e.key === ' ')) e.stopPropagation()
    // The dialog is a modal of its own: while it is open the keys belong to it (the arrows of the
    // language select and of the actions), not to the menu behind it.
    if (selected !== null) return
    if (e.key === 'Escape' && open) {
      e.stopPropagation()
      setOpen(false)
      trigger.current?.focus()
      return
    }
    if (e.key === 'ArrowDown' || e.key === 'ArrowUp') {
      // From the search field the arrows leave the field and reach the entries: down to the first, up to
      // the last. The field keeps its own keys otherwise (the caret moves, not the menu).
      if (e.target === search.current) {
        e.preventDefault()
        const list = Array.from(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])
        if (list.length === 0) return
        list[e.key === 'ArrowDown' ? 0 : list.length - 1].focus()
        return
      }
      // The search field keeps its own keys (the caret moves, not the menu).
      if (e.target instanceof HTMLInputElement) return
      e.preventDefault()
      if (!open) {
        setOpen(!blocked)
        return
      }
      const items = Array.from(menu.current?.querySelectorAll<HTMLElement>('[role="menuitem"]') ?? [])
      if (items.length === 0) return
      const i = items.indexOf(document.activeElement as HTMLElement)
      items[e.key === 'ArrowDown' ? (i + 1) % items.length : i <= 0 ? items.length - 1 : i - 1].focus()
    }
  }

  const savePdf = (): void => {
    if (!selected || !preview) return
    saveBlob(preview.blob, parseFilename(preview.contentDisposition, `${selected.id}.pdf`))
  }

  const saveWord = async (): Promise<void> => {
    if (!selected) return
    setSaving(true)
    // A new attempt starts without the refusal of the previous one: a banner that outlives its cause
    // hides the outcome of the save that follows it. The refusal of the PREVIEW is not touched: it
    // belongs to another read, and it stays until the preview itself is read again.
    setSaveRefused(false)
    try {
      const readFile = selected.fetch
      const file = await readFile('docx', locale)
      const { blob, contentDisposition, headers } = file
      saveBlob(blob, parseFilename(contentDisposition, `${selected.id}.docx`))
      const notice = layoutNoticeText(headers, getUiLocale())
      if (notice !== null) toast.warning(notice)
      if (file.notice) toast.warning(file.notice)
    } catch (err) {
      setSaveRefused(true)
      onErrorRef.current?.(err)
    } finally {
      setSaving(false)
    }
  }

  // The retry of a refused preview: the same document in the same language, read again.
  const retryPreview = (): void => {
    setAttempt((n) => n + 1)
  }

  // The print of the PREVIEW: the frame of the preview prints what it shows. The page of the application
  // behind the scrim is not printed, no request is made again and nothing is downloaded.
  const printPreview = (): void => {
    const view = frame.current?.contentWindow
    if (!view) return
    // The focus goes into the frame to print it; the keys of the frame do not reach the window listener
    // of the focus trap, so the focus comes back to the action that printed (or to the dialog itself).
    const back = document.activeElement instanceof HTMLElement ? document.activeElement : null
    view.focus()
    view.print()
    const target = back != null && dialog.current?.contains(back) ? back : (dialog.current ?? null)
    target?.focus()
  }

  const errorText =
    previewRefused || saveRefused ? (errorId ? intl.formatMessage({ id: errorId }) : msg('loadError')) : null

  // T-5464: the language is asked only when it changes the paper. A document whose locales all
  // come out of one file is the same paper in every language: no select, one line that says so.
  const onePaper =
    selected != null &&
    selected.locales.length > 1 &&
    selected.locales.every((l) => (selected.sharedLocales ?? []).includes(l))

  return (
    <div className="lf-lang lf-formmenu" ref={root} onKeyDown={onKeyDown}>
      <button
        ref={trigger}
        type="button"
        className={`lf-btn lf-btn--secondary lf-btn--s${busy ? ' is-loading' : ''}`}
        aria-haspopup="menu"
        aria-expanded={open}
        aria-busy={busy || undefined}
        aria-describedby={blocked ? reasonDomId : undefined}
        disabled={busy || blocked}
        data-testid={testId}
        onClick={() => setOpen((o) => !o)}
      >
        <FileText className="lf-icon" aria-hidden="true" />
        {label}
        <ChevronDown className="lf-icon" aria-hidden="true" />
      </button>
      {blockedReasonId && (
        <p id={reasonDomId} className="lf-hint" data-testid={`${testId}-reason`}>
          {intl.formatMessage({ id: blockedReasonId })}
        </p>
      )}
      {open && !blocked && (
        <PortalMenu anchor={trigger} menuRef={menu} label={label} align={menuAlign}>
          {searchable && (
            // The search field sits inside the popup (a panel must not clip it) and keeps its own keys.
            // It is the SHARED field of the system (`Field`): the box, the padding and the typeface of
            // the control come from `components.css`, not from a bare input (the system's own search
            // field of the shared picker, `RefPicker`, is built the same way).
            <div role="none">
              <Field label={msg('search')} hideLabel>
                <input
                  ref={search}
                  type="search"
                  aria-label={msg('search')}
                  placeholder={msg('search')}
                  data-testid={`${testId}-search`}
                  value={term}
                  onChange={(e) => setTerm(e.target.value)}
                />
              </Field>
            </div>
          )}
          {filtered.length === 0 && (
            <div role="none" className="lf-lang__item" data-testid={`${testId}-empty`}>
              {msg('noResults')}
            </div>
          )}
          {filtered.map((doc) => (
            <a
              key={doc.id}
              href="#"
              role="menuitem"
              className="lf-lang__item"
              data-testid={`${testId}-${doc.id}`}
              onClick={(e) => {
                e.preventDefault()
                pick(doc)
              }}
              onKeyDown={(e) => {
                if (e.key === ' ') {
                  e.preventDefault()
                  pick(doc)
                }
              }}
            >
              <span>{doc.name}</span>
            </a>
          ))}
        </PortalMenu>
      )}
      {/* The "⋯" menu of a phone header keeps the action mounted but hidden: there the dialog stands in the body. */}
      {selected && inBody(
        <div className="lf-scrim" data-testid={`${testId}-scrim`}>
          <div
            ref={dialog}
            className="lf-dialog lf-dialog--l"
            role="dialog"
            aria-modal="true"
            aria-labelledby={titleId}
            data-testid={`${testId}-dialog`}
            tabIndex={-1}
          >
            <div className="lf-dialog__head">
              <div>
                <h3 className="lf-dialog__title" id={titleId}>
                  {selected.name}
                </h3>
              </div>
              <button
                type="button"
                className="lf-btn lf-btn--ghost lf-btn--icon"
                aria-label={msg('close')}
                data-testid={`${testId}-dialog-close`}
                disabled={saving}
                onClick={close}
              >
                <X className="lf-icon" aria-hidden="true" />
              </button>
            </div>
            <div className="lf-dialog__body">
              {errorText != null && (
                <div data-testid={`${testId}-dialog-error`}>
                  {/* A load error carries a retry (the design system's rule 3): the refused preview is
                   *  read again on demand. The refusal of a save is retried by the save itself. */}
                  <Banner
                    tone="danger"
                    action={
                      previewRefused ? (
                        <Button
                          variant="secondary"
                          size="sm"
                          onClick={retryPreview}
                          data-testid={`${testId}-retry`}
                        >
                          {msg('retry')}
                        </Button>
                      ) : undefined
                    }
                  >
                    {errorText}
                  </Banner>
                </div>
              )}
              {onePaper ? (
                <p data-testid={`${testId}-one-paper`}>{msg('onePaper')}</p>
              ) : (
                <Select
                  label={msg('language')}
                  width="s"
                  options={selected.locales.map((l) => ({ value: l, label: UI_LOCALE_LABELS[l as UiLocale] ?? l }))}
                  value={locale}
                  onChange={setLocale}
                />
              )}
              {previewNotices.map((text) => (
                <div key={text} data-testid={`${testId}-notice`}>
                  <Banner tone="warning">{text}</Banner>
                </div>
              ))}
              {pdfFailed !== null && (
                <div data-testid={`${testId}-pdf-failed`}>
                  <Banner
                    tone="warning"
                    action={
                      pdfFailed.retry ? (
                        <Button variant="secondary" size="sm" onClick={retryPreview} data-testid={`${testId}-retry`}>
                          {msg('retry')}
                        </Button>
                      ) : undefined
                    }
                  >
                    {printMessage(pdfFailed.messageId, uiLocale)}
                  </Banner>
                </div>
              )}
              {!hasPdf && pdfFailed === null && (
                <p data-testid={`${testId}-word-only`}>
                  {ownTemplate ? printMessage('print.template.wordOnly', uiLocale) : msg('wordOnly')}
                </p>
              )}
              {hasPdf && !previewRefused && (preview == null || !frameReady) && (
                <p data-testid={`${testId}-loading`}>{msg('loading')}</p>
              )}
              {hasPdf && previewUrl != null && (
                <iframe
                  ref={frame}
                  className="lf-print-preview"
                  title={selected.name}
                  src={previewUrl}
                  data-testid={`${testId}-preview`}
                  onLoad={() => setFrameReady(true)}
                />
              )}
            </div>
            <div className="lf-dialog__foot">
              {hasPdf && (
                <Button
                  variant="primary"
                  onClick={savePdf}
                  disabled={preview == null || saving}
                  data-testid={`${testId}-save-pdf`}
                >
                  {msg('savePdf')}
                </Button>
              )}
              {hasDocx && (
                <Button
                  variant={hasPdf ? 'secondary' : 'primary'}
                  onClick={() => void saveWord()}
                  loading={saving}
                  data-testid={`${testId}-save-word`}
                >
                  {msg('saveWord')}
                </Button>
              )}
              {hasPdf && (
                <Button
                  variant="secondary"
                  onClick={printPreview}
                  disabled={preview == null || saving || !frameReady}
                  data-testid={`${testId}-print`}
                >
                  {msg('print')}
                </Button>
              )}
            </div>
          </div>
        </div>,
        phone,
      )}
    </div>
  )
}
