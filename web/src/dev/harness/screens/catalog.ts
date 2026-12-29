/** The screens of the catalog area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the `catalog_items` module: the items and the lots.
 */
import { catalogItemsScreens } from '../fixtures/catalogItems'
import { catalogLotsScreens } from '../fixtures/catalogLots'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...catalogItemsScreens,
  ...catalogLotsScreens,
]
