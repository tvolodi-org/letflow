import { createContext, useContext, useLayoutEffect, type ReactNode } from 'react'

/** T-5100: the type of a page sets the width of its column (design rule 16 of the platform design
 *  system, owner 23 Dec 2026: half of a 2133 px window was empty because only a hand-kept list of
 *  routes was wide).
 *  `data` fills the window (lists, tables, boards, registers, master-detail), `form` is the narrow
 *  column of one record (create, edit, settings), `reading` is the measure column (long text,
 *  help). The default is `data`; a form or a settings page opts OUT by declaring `form`.
 *  T-5103: the default is the default now — the list of the fluid paths that the shell used as a
 *  fallback for a page that declares nothing is gone, so an undeclared page is `data`. */
export type PageType = 'data' | 'form' | 'reading'

export interface PageTypeContextValue {
  /** The type the page of the shell declared; undefined when it declared none. */
  type?: PageType
  /** Declares the type of the page of the shell, or withdraws it (undefined). */
  setType: (type?: PageType) => void
}

/** The default setter is a no-op: a page rendered outside the shell (a unit test, the dev harness)
 *  keeps working instead of failing. */
const PageTypeContext = createContext<PageTypeContextValue>({ type: undefined, setType: () => {} })

/** The shell provides the context around the page it renders. */
export function PageTypeProvider({
  value,
  children,
}: {
  value: PageTypeContextValue
  children: ReactNode
}) {
  return <PageTypeContext.Provider value={value}>{children}</PageTypeContext.Provider>
}

/** The declaration of the type of the page this component is rendered in. It renders nothing.
 *
 *  The setter runs in a layout effect (before the first paint), so the shell draws the column of
 *  the declared type together with the page. The cleanup withdraws the declaration when the page
 *  goes away: a navigation unmounts the old page and mounts the new one in one commit, so the
 *  cleanup of the old page runs before the declaration of the new one, and a page that declares
 *  nothing falls back to the rule of the shell. The shell never resets the value itself on a path
 *  change: it would clobber the declaration of the page that is mounting. */
export function PageTypeDeclaration({ type }: { type: PageType }) {
  const { setType } = useContext(PageTypeContext)
  useLayoutEffect(() => {
    setType(type)
    return () => setType(undefined)
  }, [setType, type])
  return null
}
