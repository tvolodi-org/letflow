/** NumberSequencesIntlProvider — T-3813. Provides the number sequences catalog in the active UI language. */
import { createModuleIntlProvider } from '@/i18n/createModuleIntlProvider'
import { numberSequencesMessages } from './numberSequencesMessages'

export const NumberSequencesIntlProvider = createModuleIntlProvider(numberSequencesMessages)
