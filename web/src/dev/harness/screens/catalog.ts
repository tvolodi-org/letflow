/** The screens of the catalog area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `catalog_items` module: the items and the lots.
 */
import { catalogLotsScreens } from '../fixtures/catalogLots'
import { catalogItemsScreens } from '../fixtures/catalogItems'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...catalogLotsScreens,
  ...catalogItemsScreens,
]
