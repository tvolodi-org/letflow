/** hrRecordPanels — the HR module's contribution to the record of another module (T-4411, the owner
 *  rule of 15 Dec 2026: the Company signer is a SETTING of the company, so its dated table is a tab of
 *  the legal-entity record and not a screen of its own).
 *
 *  `web/src/modules/registry.ts` holds the list of the contributions: it is the one file that imports
 *  module code (0039 D3), so the host module (org) reads the registry and never this file — the org
 *  module imports no HR code.
 */
import type { RecordPanelContribution } from '@/modules/types'
import { HrSignersPanel } from './HrSignersPanel'
import { hrMessages } from './hrMessages'
import { HR_ACCESS } from './hrPermissions'

export const hrRecordPanels: RecordPanelContribution[] = [
  {
    moduleId: 'hr',
    hostType: 'org_legal_entity',
    tabId: 'signers',
    permission: HR_ACCESS,
    label: (locale) => hrMessages[locale]['hr.signers.tab'],
    panel: HrSignersPanel,
  },
]
