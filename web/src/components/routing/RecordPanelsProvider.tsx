/** RecordPanelsProvider — the panels that one module contributes to the record of another module (T-4411, the
 *  owner rule of 15 Dec 2026: the Company signer is a SETTING of the company, so its dated table is a tab of
 *  the legal-entity record and not a screen of its own).
 *
 *  The list is held by `web/src/modules/registry.ts` — the one file that may import module code (0039 D3) —
 *  and handed to the screens through this provider, which the registry puts around the routes of every
 *  module. The HOST module reads the list with `useRecordPanels()` and never imports the contributing
 *  module: the org module shows a tab of the HR panel without importing a line of the HR module.
 *
 *  A module may NOT import the registry itself: the registry imports every module, so a module that
 *  imports it back closes a cycle, and the registry's own body then reads a module definition that is not
 *  built yet (the route table ends up empty and every module route answers "no route matched"). That is
 *  why the list travels through the context and not through an import.
 */
import { createContext, useContext, type ReactNode } from 'react'
import type { RecordPanelContribution } from '@/modules/types'

const RecordPanelsContext = createContext<RecordPanelContribution[]>([])

/** The panels of the record of another module. The value is the list of the registry; a screen that is
 *  rendered outside the routes of the registry (a harness fixture, a test) sees an empty list. */
export function useRecordPanels(): RecordPanelContribution[] {
  return useContext(RecordPanelsContext)
}

export function RecordPanelsProvider({
  panels,
  children,
}: {
  panels: RecordPanelContribution[]
  children: ReactNode
}) {
  return <RecordPanelsContext.Provider value={panels}>{children}</RecordPanelsContext.Provider>
}
