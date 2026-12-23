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
 *  file, says in one line that the form prints as Word only, and has no print action.
 *
 *  The component holds NO permission and offers nothing outside `documents`: the caller decides which
 *  documents the screen has and what the refusals of the server say (`errorId`, `onError`). Its own words
 *  live in `printPreviewMessages.ts` (en/ru/kk); the name of a document comes from the catalogue of the
 *  module that owns it.
 *
 *  The modal is NOT `Dialog.tsx`: that one has one confirm and one cancel in its footer, and this dialog has
 *  three actions. It uses the rules of `useModalFocus.ts` (the focus trap, Escape, the focus back to the
 *  opener) and the markup of the platform dialog (the classes of `components.css`).
 */
import React, { useEffect, useId, useMemo, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { ChevronDown, FileText, X } from 'lucide-react'
import { Banner } from './Banner'
import { Button } from './Button'
import { PortalMenu } from './PortalMenu'
import { Select } from './Select'
import { usePrintPreviewMessage } from './printPreviewMessages'
import { useModalFocus } from './useModalFocus'
import { useObjectUrl } from '@/hooks/useObjectUrl'
import { UI_LOCALE_LABELS, type UiLocale } from '@/i18n/uiLocaleStore'
import { parseFilename } from '@/lib/parseFilename'
import { saveBlob } from '@/lib/saveBlob'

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
  /** Reads the file: the module's own call of the print route (the getBlob of the API client).
   *  Declared as a property, not as a method: the guard of the tree (`raw-fetch-outside-client`)
   *  refuses a raw fetch call outside `web/src/api/client.ts`, and this component calls no
   *  network at all -- it calls the caller. */
  fetch: (format: PrintFormat, locale: string) => Promise<{ blob: Blob; contentDisposition: string | null }>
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
  } = props
  const intl = useIntl()
  const msg = usePrintPreviewMessage()
  const [open, setOpen] = useState(initialOpen)
  const [term, setTerm] = useState('')
  const [selected, setSelected] = useState<PrintDocument | null>(null)
  const [locale, setLocale] = useState(defaultLocale)
  const [preview, setPreview] = useState<{ blob: Blob; contentDisposition: string | null } | null>(null)
  const [refused, setRefused] = useState(false)
  const [saving, setSaving] = useState(false)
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
  const hasPdf = selected?.formats.includes('pdf') ?? false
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
    if (!selected.formats.includes('pdf')) {
      setPreview(null)
      setRefused(false)
      return
    }
    let cancelled = false
    setPreview(null)
    setRefused(false)
    const readFile = selected.fetch
    readFile('pdf', locale).then(
      (file) => {
        if (!cancelled) setPreview(file)
      },
      (err) => {
        if (cancelled) return
        setRefused(true)
        onErrorRef.current?.(err)
      },
    )
    return () => {
      cancelled = true
    }
  }, [selected, locale])

  const close = (): void => {
    setSelected(null)
    setPreview(null)
    setRefused(false)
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
    setRefused(false)
    // The opener of the dialog is the trigger: the focus comes back to it when the dialog closes.
    trigger.current?.focus()
    setSelected(doc)
    setLocale(doc.locales.includes(defaultLocale) ? defaultLocale : (doc.locales[0] ?? defaultLocale))
  }

  const onKeyDown = (e: React.KeyboardEvent) => {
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
    // hides the outcome of the save that follows it.
    setRefused(false)
    try {
      const readFile = selected.fetch
      const { blob, contentDisposition } = await readFile('docx', locale)
      saveBlob(blob, parseFilename(contentDisposition, `${selected.id}.docx`))
    } catch (err) {
      setRefused(true)
      onErrorRef.current?.(err)
    } finally {
      setSaving(false)
    }
  }

  // The print of the PREVIEW: the frame of the preview prints what it shows. The page of the application
  // behind the scrim is not printed, no request is made again and nothing is downloaded.
  const printPreview = (): void => {
    const view = frame.current?.contentWindow
    if (!view) return
    view.focus()
    view.print()
  }

  const errorText = refused ? (errorId ? intl.formatMessage({ id: errorId }) : msg('loadError')) : null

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
        <PortalMenu anchor={trigger} menuRef={menu} label={label}>
          {searchable && (
            // The search field sits inside the popup (a panel must not clip it) and keeps its own keys.
            <div role="none">
              <input
                ref={search}
                type="search"
                className="lf-control"
                aria-label={msg('search')}
                placeholder={msg('search')}
                data-testid={`${testId}-search`}
                value={term}
                onChange={(e) => setTerm(e.target.value)}
              />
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
      {selected && (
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
                  <Banner tone="danger">{errorText}</Banner>
                </div>
              )}
              <Select
                label={msg('language')}
                width="s"
                options={selected.locales.map((l) => ({ value: l, label: UI_LOCALE_LABELS[l as UiLocale] ?? l }))}
                value={locale}
                onChange={setLocale}
              />
              {!hasPdf && <p data-testid={`${testId}-word-only`}>{msg('wordOnly')}</p>}
              {hasPdf && !refused && (preview == null || !frameReady) && (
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
                  variant="secondary"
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
        </div>
      )}
    </div>
  )
}
