/** The screens of the hr area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the `hr` module: the employees, the orders, the hirings, the registers, the timesheets,
 *  the leave, the contracts, the calendar and the company signers.
 */
import { hrScreens } from '../fixtures/hr'
import { hrCalendarScreens } from '../fixtures/hrCalendar'
import { hrCardDocumentScreens } from '../fixtures/hrCardDocuments'
import { hrContractScreens } from '../fixtures/hrContract'
import { hrEmployeeScreens } from '../fixtures/hrEmployees'
import { hrHiringsScreens } from '../fixtures/hrHirings'
import { hrLeaveScreens } from '../fixtures/hrLeave'
import { hrNavScreens } from '../fixtures/hrNav'
import { hrOpenProcessesScreens } from '../fixtures/hrOpenProcesses'
import { hrOrdersScreens } from '../fixtures/hrOrders'
import { hrRegistersScreens } from '../fixtures/hrRegisters'
import { hrSeriesScreens } from '../fixtures/hrSeries'
import { hrTimesheetScreens } from '../fixtures/hrTimesheet'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...hrScreens,
  ...hrCalendarScreens,
  ...hrCardDocumentScreens,
  ...hrContractScreens,
  ...hrEmployeeScreens,
  ...hrHiringsScreens,
  ...hrLeaveScreens,
  ...hrNavScreens,
  ...hrOpenProcessesScreens,
  ...hrOrdersScreens,
  ...hrRegistersScreens,
  ...hrSeriesScreens,
  ...hrTimesheetScreens,
]
