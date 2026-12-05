/** IntegrationMappingsIntlProvider — BP-DESIGNER-19. Provides the mappings catalog in the active UI language. */
import { createModuleIntlProvider } from './createModuleIntlProvider'
import { integrationMappingsMessages } from './integrationMappingsMessages'

export const IntegrationMappingsIntlProvider = createModuleIntlProvider(integrationMappingsMessages)
