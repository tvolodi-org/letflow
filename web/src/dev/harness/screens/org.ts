/** The screens of the org area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the `org` module: the legal companies, the sites, the units, the positions and the
 *  employees.
 */
import { orgLegal, orgSites, orgUnits, orgUnitsNewChild, orgUnitsMissingRefs, orgUnitsRefsUnpicked, orgUnitsCreate404, orgPositions, orgEmployees, orgListScreens, orgCreateScreens, orgEmptyPickerScreens, orgMissingHintScreens, orgEmployeesSearch, orgEmployeesNoMatch } from '../orgFixtures'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  orgLegal,
  orgSites,
  orgUnits,
  orgUnitsNewChild,
  orgUnitsMissingRefs,
  orgUnitsRefsUnpicked,
  orgUnitsCreate404,
  orgPositions,
  orgEmployees,
  ...orgListScreens,
  ...orgCreateScreens,
  ...orgEmptyPickerScreens,
  ...orgMissingHintScreens,
  orgEmployeesSearch,
  orgEmployeesNoMatch,
]
