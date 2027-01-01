/** The screens of the hr area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `hr` module: the employees, the orders, the hirings, the registers, the timesheets,
 *  the leave, the contracts, the calendar and the company signers.
 */
import { hrNavScreens } from '../fixtures/hrNav'
import { hrEmployeeScreens } from '../fixtures/hrEmployees'
import { hrCardDocumentScreens } from '../fixtures/hrCardDocuments'
import { hrOrdersScreens } from '../fixtures/hrOrders'
import { hrHiringsScreens } from '../fixtures/hrHirings'
import { hrRegistersScreens } from '../fixtures/hrRegisters'
import { hrSeriesScreens } from '../fixtures/hrSeries'
import { hrTimesheetScreens } from '../fixtures/hrTimesheet'
import { hrLeaveScreens } from '../fixtures/hrLeave'
import { hrContractScreens } from '../fixtures/hrContract'
import { hrScreens } from '../fixtures/hr'
import { hrCalendarScreens } from '../fixtures/hrCalendar'
import { hrOpenProcessesScreens } from '../fixtures/hrOpenProcesses'
import { hrSignersScreens } from '../fixtures/hrSigners'
import { own } from './frame'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...own(hrNavScreens),
  ...hrEmployeeScreens,
  ...hrCardDocumentScreens,
  ...hrOrdersScreens,
  ...hrHiringsScreens,
  ...hrRegistersScreens,
  ...hrSeriesScreens,
  ...hrTimesheetScreens,
  ...hrLeaveScreens,
  ...hrContractScreens,
  ...hrScreens,
  ...hrCalendarScreens,
  ...hrOpenProcessesScreens,
  ...hrSignersScreens,
]
