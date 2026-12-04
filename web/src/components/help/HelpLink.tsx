/** HelpLink — T-1560, reworked in T-1872. A ghost button in a page header that opens the help of the screen in a side
 *  panel. It stays on the same route and uses a same-URL history entry so browser Back closes the panel without
 *  unmounting the screen or its form state. The label comes from the caller's message catalogue; `children` is the
 *  help body and `title` its panel heading. `defaultOpen` exists only for the screen harness. */
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { HelpSidePanel } from './HelpSidePanel'

export interface HelpLinkProps {
  label: string
  closeLabel: string
  title: string
  children: ReactNode
  defaultOpen?: boolean
}

export function HelpLink({ label, closeLabel, title, children, defaultOpen = false }: HelpLinkProps) {
  const [open, setOpen] = useState(defaultOpen)
  const historyEntry = useRef(false)
  useEffect(() => {
    if (!open) return
    const onPopState = () => {
      historyEntry.current = false
      setOpen(false)
    }
    window.addEventListener('popstate', onPopState)
    return () => window.removeEventListener('popstate', onPopState)
  }, [open])
  const showHelp = () => {
    window.history.pushState({ ...((window.history.state as object | null) ?? {}), helpPanel: true }, '', window.location.href)
    historyEntry.current = true
    setOpen(true)
  }
  const hideHelp = () => {
    if (historyEntry.current) window.history.back()
    historyEntry.current = false
    setOpen(false)
  }
  return (
    <>
      <button type="button" className="lf-btn lf-btn--ghost" data-testid="help-link" aria-haspopup="dialog" onClick={showHelp}>
        {label}
      </button>
      {open && (
        <HelpSidePanel title={title} closeLabel={closeLabel} onClose={hideHelp}>
          {children}
        </HelpSidePanel>
      )}
    </>
  )
}
