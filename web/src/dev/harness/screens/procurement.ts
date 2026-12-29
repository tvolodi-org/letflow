/** The screens of the procurement area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `procurement` module.
 */
import { procurementScreens } from '../fixtures/procurement'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...procurementScreens,
]
