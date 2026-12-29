/** The screens of the codes area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the `codes` module: the codes page, the label printing, the paged list and the codes
 *  of a record.
 */
import { codesModuleScreens } from '../fixtures/codes'
import { codesLabelScreens } from '../fixtures/codesLabels'
import { codesPagedScreens } from '../fixtures/codesPaged'
import { recordCodesScreens } from '../fixtures/recordCodes'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...codesModuleScreens,
  ...codesLabelScreens,
  ...codesPagedScreens,
  ...recordCodesScreens,
]
