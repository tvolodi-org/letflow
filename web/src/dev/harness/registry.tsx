/** The screens of the harness (task S0d): every screen task adds one entry to the file of its module under
 *  `screens/` (T-5440). This file only joins the modules: it holds no screen of its own, so two screen tasks
 *  of two modules never edit it and the merges of the registry stop. */
import { MODULE_SCREENS } from './screens'
import type { HarnessScreen } from './types'

export const HARNESS_SCREENS: Record<string, HarnessScreen> = Object.fromEntries(
  Object.values(MODULE_SCREENS).flat().map(s => [s.name, s]),
)
