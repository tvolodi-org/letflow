/** The screens of the platform area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the platform tenant: the tenants, the onboarding, the operator's pages,
 *  the webhooks and the scheduled jobs.
 */
import { editTenantPageScreens } from '../fixtures/editTenantPage'
import { moduleInstallScreens } from '../fixtures/moduleInstall'
import { moduleNotInstalledScreens } from '../fixtures/moduleNotInstalled'
import { orgListScreens, orgUnits } from '../orgFixtures'
import { catalogItemsLotsCreate } from '../fixtures/catalogLots'
import { assetsScreens } from '../fixtures/assets'
import { locationsScreens } from '../fixtures/locations'
import { moduleRolloutsScreens } from '../fixtures/moduleRollouts'
import { platformCallPickerScreens } from '../fixtures/platformCallPicker'
import { platformOperatorScreens } from '../fixtures/platformOperatorScreens'
import { platformOperatorScreens2 } from '../fixtures/platformOperatorScreens2'
import { registerTenantDesignerScreens } from '../fixtures/registerTenantDesigner'
import { registerTenantEntryScreens } from '../fixtures/registerTenantEntry'
import { registerTenantPageScreens } from '../fixtures/registerTenantPage'
import { scheduledJobsScreens } from '../fixtures/scheduledJobs'
import { signupScreens } from '../fixtures/signupScreens'
import { tenantSwitchScreens } from '../fixtures/tenantSwitch'
import { tenantsFirstAdminScreens } from '../fixtures/tenantsFirstAdmin'
import { tenantsPageScreens } from '../fixtures/tenantsPage'
import { webhooksScreens } from '../fixtures/webhooks'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...editTenantPageScreens,
  ...moduleInstallScreens,
  ...moduleNotInstalledScreens([...orgListScreens, orgUnits, catalogItemsLotsCreate, ...assetsScreens, ...locationsScreens]),
  ...moduleRolloutsScreens,
  ...platformCallPickerScreens,
  ...platformOperatorScreens,
  ...platformOperatorScreens2,
  ...registerTenantDesignerScreens,
  ...registerTenantEntryScreens,
  ...registerTenantPageScreens,
  ...scheduledJobsScreens,
  ...signupScreens,
  ...tenantSwitchScreens,
  ...tenantsFirstAdminScreens,
  ...tenantsPageScreens,
  ...webhooksScreens,
]
