/** The modules of the harness and the screens of each (T-5440). One file per module: the screens of a module
 *  are registered in the file of that module, so two screen tasks of different modules never edit one file.
 *  The registry joins the modules; a test reads this map. */
import { moduleScreens as assetsScreens } from './assets'
import { moduleScreens as catalogScreens } from './catalog'
import { moduleScreens as codesScreens } from './codes'
import { moduleScreens as coreScreens } from './core'
import { moduleScreens as examScreens } from './exam'
import { moduleScreens as hrScreens } from './hr'
import { moduleScreens as locationsScreens } from './locations'
import { moduleScreens as maintenanceScreens } from './maintenance'
import { moduleScreens as orgScreens } from './org'
import { moduleScreens as platformScreens } from './platform'
import { moduleScreens as procurementScreens } from './procurement'
import { moduleScreens as stockScreens } from './stock'
import type { HarnessScreen } from '../types'

export const MODULE_SCREENS: Record<string, HarnessScreen[]> = {
  core: coreScreens,
  platform: platformScreens,
  org: orgScreens,
  hr: hrScreens,
  stock: stockScreens,
  assets: assetsScreens,
  maintenance: maintenanceScreens,
  procurement: procurementScreens,
  exam: examScreens,
  codes: codesScreens,
  catalog: catalogScreens,
  locations: locationsScreens,
}
