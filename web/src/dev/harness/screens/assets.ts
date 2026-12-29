/** The screens of the assets area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the `assets` module: the cards, the documents, the counts and the settings.
 */
import { assetCardPhotosScreens } from '../fixtures/assetCardPhotos'
import { assetsScreens } from '../fixtures/assets'
import { assetsCardActionsScreens } from '../fixtures/assetsCardActions'
import { assetsCountsScreens } from '../fixtures/assetsCounts'
import { assetsDocumentsScreens } from '../fixtures/assetsDocuments'
import { assetsIssueRefusedScreens } from '../fixtures/assetsDocumentsIssueRefused'
import { assetsKindChangeScreens } from '../fixtures/assetsDocumentsKindChange'
import { assetsOpeningScreens } from '../fixtures/assetsDocumentsOpening'
import { assetsPrintButtonsScreens } from '../fixtures/assetsPrintButtons'
import { assetsPrintFallbackNoticeScreens } from '../fixtures/assetsPrintFallbackNotice'
import { assetsSettingsScreens } from '../fixtures/assetsSettings'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...assetCardPhotosScreens,
  ...assetsScreens,
  ...assetsCardActionsScreens,
  ...assetsCountsScreens,
  ...assetsDocumentsScreens,
  ...assetsIssueRefusedScreens,
  ...assetsKindChangeScreens,
  ...assetsOpeningScreens,
  ...assetsPrintButtonsScreens,
  ...assetsPrintFallbackNoticeScreens,
  ...assetsSettingsScreens,
]
