/** The screens of the maintenance area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the `maintenance` module: the orders, the plans, the calendar, the classes and
 *  the settings.
 */
import { maintenanceScreens } from '../fixtures/maintenance'
import { maintenanceCalendarScreens } from '../fixtures/maintenanceCalendar'
import { maintenanceClassesScreens } from '../fixtures/maintenanceClasses'
import { maintenanceMetersScreens } from '../fixtures/maintenanceMeters'
import { maintenanceOrdersScreens } from '../fixtures/maintenanceOrders'
import { maintenancePlanScreens } from '../fixtures/maintenancePlan'
import { maintenancePlansScreens } from '../fixtures/maintenancePlans'
import { maintenanceSettingsScreens } from '../fixtures/maintenanceSettings'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...maintenanceScreens,
  ...maintenanceCalendarScreens,
  ...maintenanceClassesScreens,
  ...maintenanceMetersScreens,
  ...maintenanceOrdersScreens,
  ...maintenancePlanScreens,
  ...maintenancePlansScreens,
  ...maintenanceSettingsScreens,
]
