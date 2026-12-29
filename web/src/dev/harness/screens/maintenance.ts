/** The screens of the maintenance area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `maintenance` module: the orders, the plans, the calendar, the classes and the
 *  settings.
 */
import { maintenanceScreens } from '../fixtures/maintenance'
import { maintenanceOrdersScreens } from '../fixtures/maintenanceOrders'
import { maintenancePlanScreens } from '../fixtures/maintenancePlan'
import { maintenanceCalendarScreens } from '../fixtures/maintenanceCalendar'
import { maintenanceClassesScreens } from '../fixtures/maintenanceClasses'
import { maintenancePlansScreens } from '../fixtures/maintenancePlans'
import { maintenanceSettingsScreens } from '../fixtures/maintenanceSettings'
import { maintenanceMetersScreens } from '../fixtures/maintenanceMeters'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...maintenanceScreens,
  ...maintenanceOrdersScreens,
  ...maintenancePlanScreens,
  ...maintenanceCalendarScreens,
  ...maintenanceClassesScreens,
  ...maintenancePlansScreens,
  ...maintenanceSettingsScreens,
  ...maintenanceMetersScreens,
]
