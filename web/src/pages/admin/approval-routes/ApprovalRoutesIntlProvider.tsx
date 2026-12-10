/** ApprovalRoutesIntlProvider — BP-PLATFORM-39 part C. Provides the approval routes catalog in the active UI language. */
import { createModuleIntlProvider } from '@/i18n/createModuleIntlProvider'
import { approvalRoutesMessages } from './approvalRoutesMessages'

export const ApprovalRoutesIntlProvider = createModuleIntlProvider(approvalRoutesMessages)
