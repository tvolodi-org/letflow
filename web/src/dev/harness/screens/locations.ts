/** The screens of the locations area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `locations` module: the tree and the links.
 */
import { locationsScreens } from '../fixtures/locations'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...locationsScreens,
]
