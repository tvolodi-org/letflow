/** The screens of the assets area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `assets` module: the cards, the documents, the counts and the settings.
 */
import { assetsScreens } from '../fixtures/assets'
import { assetsDocumentsScreens } from '../fixtures/assetsDocuments'
import { assetsIssueRefusedScreens } from '../fixtures/assetsDocumentsIssueRefused'
import { assetsCardActionsScreens } from '../fixtures/assetsCardActions'
import { assetsKindChangeScreens } from '../fixtures/assetsDocumentsKindChange'
import { assetsOpeningScreens } from '../fixtures/assetsDocumentsOpening'
import { assetsPrintButtonsScreens } from '../fixtures/assetsPrintButtons'
import { assetsCountsScreens } from '../fixtures/assetsCounts'
import { assetCardPhotosScreens } from '../fixtures/assetCardPhotos'
import { assetsSettingsScreens } from '../fixtures/assetsSettings'
import { assetsPrintFallbackNoticeScreens } from '../fixtures/assetsPrintFallbackNotice'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...assetsScreens,
  ...assetsDocumentsScreens,
  ...assetsIssueRefusedScreens,
  ...assetsCardActionsScreens,
  ...assetsKindChangeScreens,
  ...assetsOpeningScreens,
  ...assetsPrintButtonsScreens,
  ...assetsCountsScreens,
  ...assetCardPhotosScreens,
  ...assetsSettingsScreens,
  ...assetsPrintFallbackNoticeScreens,
]
