/** The screens of the codes area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `codes` module: the codes page, the label printing, the paged list and the codes of
 *  a record.
 */
import { codesModuleScreens } from '../fixtures/codes'
import { recordCodesScreens } from '../fixtures/recordCodes'
import { codesLabelScreens } from '../fixtures/codesLabels'
import { codesPagedScreens } from '../fixtures/codesPaged'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...codesModuleScreens,
  ...recordCodesScreens,
  ...codesLabelScreens,
  ...codesPagedScreens,
]
