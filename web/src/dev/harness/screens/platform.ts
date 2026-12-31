/** The screens of the platform area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the platform tenant: the tenants, the onboarding, the operator's pages, the webhooks
 *  and the scheduled jobs.
 */
import { platformCallPickerScreens } from '../fixtures/platformCallPicker'
import { registerTenantDesignerScreens } from '../fixtures/registerTenantDesigner'
import { registerTenantPageScreens } from '../fixtures/registerTenantPage'
import { signupScreens } from '../fixtures/signupScreens'
import { editTenantPageScreens } from '../fixtures/editTenantPage'
import { registerTenantEntryScreens } from '../fixtures/registerTenantEntry'
import { tenantSwitchScreens } from '../fixtures/tenantSwitch'
import { scheduledJobsScreens } from '../fixtures/scheduledJobs'
import { tenantsPageScreens } from '../fixtures/tenantsPage'
import { moduleInstallScreens } from '../fixtures/moduleInstall'
import { tenantsFirstAdminScreens } from '../fixtures/tenantsFirstAdmin'
import { moduleNotInstalledScreens } from '../fixtures/moduleNotInstalled'
import { orgListScreens, orgUnits } from '../orgFixtures'
import { catalogItemsLotsCreate } from '../fixtures/catalogLots'
import { assetsScreens } from '../fixtures/assets'
import { locationsScreens } from '../fixtures/locations'
import { webhooksScreens } from '../fixtures/webhooks'
import { platformOperatorScreens } from '../fixtures/platformOperatorScreens'
import { platformOperatorScreens2 } from '../fixtures/platformOperatorScreens2'
import { none, own } from './frame'
import { usersT5432Screens } from '../fixtures/usersT5432'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...platformCallPickerScreens,
  ...registerTenantDesignerScreens,
  ...registerTenantPageScreens,
  ...none(signupScreens),
  ...editTenantPageScreens,
  ...own(registerTenantEntryScreens),
  ...own(tenantSwitchScreens),
  ...scheduledJobsScreens,
  ...tenantsPageScreens,
  ...own(moduleInstallScreens),
  ...tenantsFirstAdminScreens,
  ...moduleNotInstalledScreens([...orgListScreens, orgUnits, catalogItemsLotsCreate, ...assetsScreens, ...locationsScreens]),
  ...webhooksScreens,
  ...platformOperatorScreens,
  ...platformOperatorScreens2,
  ...usersT5432Screens,
]
