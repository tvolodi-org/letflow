/** The screens of the exam area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `exam` module: the assignments, the builder and the page types.
 */
import { examAssignmentsScreens } from '../fixtures/examAssignments'
import { examPageTypeScreens } from '../fixtures/examPageTypes'
import { examBuilderScreens } from '../fixtures/examBuilder'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...examAssignmentsScreens,
  ...examPageTypeScreens,
  ...examBuilderScreens,
]
