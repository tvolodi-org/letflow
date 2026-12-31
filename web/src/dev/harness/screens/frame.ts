/** The frame around a harness screen (T-5426). The harness draws a screen inside the REAL frame of the
 *  product (AppShell: side menu, top bar, the content column of the type the page declares), so a shot shows
 *  what a user sees. A screen that mounts AppShell itself must not be drawn inside a second frame, and a page
 *  that has no frame in the product (the public pages) or a showcase that draws its own top bar must be drawn
 *  without one. */
import type { HarnessScreen } from '../types'

/** Marks the screens that mount AppShell themselves, so HarnessPage draws no second frame around them.
 *  `mountsShell` narrows the group to the screens that do (some groups mix both kinds). */
export const own = (screens: HarnessScreen[], mountsShell: (name: string) => boolean = () => true): HarnessScreen[] =>
  screens.map((s) => (mountsShell(s.name) ? { ...s, frame: 'own' } : s))

/** Draws the screens without a frame: the real page has none (the public pages), or the screen is a component
 *  showcase that draws its own top bar. */
export const none = (screens: HarnessScreen[]): HarnessScreen[] =>
  screens.map((s) => ({ ...s, frame: 'none' as const }))
