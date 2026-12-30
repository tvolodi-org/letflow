/** Harness fixtures of T-5434: the shared row menu opened on the three screens that use it. Each screen is an existing
 *  fixture with one click on the row's "⋯" trigger (the shot tool cannot click). */
import { useEffect, type ReactElement } from 'react'
import type { HarnessScreen } from '../types'
import { definitionListScreens } from './definitionList'
import { officialFormTemplatesScreens } from './officialFormTemplates'
import { platformOperatorScreens } from './platformOperatorScreens'

/** Clicks the trigger once the rows have rendered. The shot tool captures from the top of the document, so a row
 *  below the middle of the window is brought into the shot by shifting the page up, not by scrolling it. */
export function OpenMenu({ id, children }: { id: string; children: ReactElement }) {
  useEffect(() => {
    let tries = 0
    const timer = window.setInterval(() => {
      const trigger = document.querySelector<HTMLElement>(`[data-testid="${id}"]`)
      tries += 1
      if (trigger == null && tries < 100) return
      window.clearInterval(timer)
      const below = (trigger?.getBoundingClientRect().top ?? 0) - window.innerHeight / 2
      if (below > 0) document.body.style.marginTop = `-${Math.round(below)}px`
      trigger?.click()
    }, 50)
    return () => window.clearInterval(timer)
  }, [id])
  return children
}

const opened = (name: string, source: HarnessScreen[], sourceName: string, id: string): HarnessScreen => {
  const screen = source.find((s) => s.name === sourceName)!
  return { ...screen, name, render: (ctx) => <OpenMenu id={id}>{screen.render(ctx)}</OpenMenu> }
}

export const rowMenuScreens: HarnessScreen[] = [
  opened('row-menu-definitions', definitionListScreens, 'pd-list-copy', 'def-actions-a1'),
  opened('row-menu-services', platformOperatorScreens, 'platform-services', 'service-actions-geocoder'),
  opened('row-menu-versions', officialFormTemplatesScreens, 'official-forms-constants-fields', 'official-form-actions-00000000-0000-4000-8000-000000000003'),
]
