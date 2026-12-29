/** The screens of the stock area of the harness (T-5440). One file per module: a new screen of this
 *  module is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes. The screens of the `stock` module: the documents, the balances, the journal, the counts, the quick
 *  counts, the workbook import and the official forms of the stock.
 */
import { conclusionScreens } from '../fixtures/conclusionScreens'
import { linesEditorScreens } from '../fixtures/linesEditor'
import { lowStockScreens } from '../fixtures/lowStockScreens'
import { officialFormsScreens } from '../fixtures/officialForms'
import { quickCountDocumentScreens } from '../fixtures/quickCountDocumentScreens'
import { quickCountFormatScreens } from '../fixtures/quickCountFormats'
import { quickCountScreens } from '../fixtures/quickCountScreens'
import { stockScreens } from '../fixtures/stock'
import { stockBalanceHistoryScreens } from '../fixtures/stockBalanceHistory'
import { stockBalancesLayoutScreens } from '../fixtures/stockBalancesLayout'
import { stockBalancesShellScreens } from '../fixtures/stockBalancesShell'
import { stockBusyScreens } from '../fixtures/stockBusy'
import { stockCountScreens } from '../fixtures/stockCounts'
import { stockCountDiffScreens } from '../fixtures/stockCountsDiff'
import { stockCountPostingScreens } from '../fixtures/stockCountsPosting'
import { stockDocumentsScreens } from '../fixtures/stockDocuments'
import { stockDocumentsEditScreens } from '../fixtures/stockDocumentsEdit'
import { stockDocumentsKeyReuseScreens } from '../fixtures/stockDocumentsKeyReuse'
import { stockDocumentsLayoutScreens } from '../fixtures/stockDocumentsLayout'
import { stockEmptyPickersScreens } from '../fixtures/stockEmptyPickers'
import { stockInspectionScreens } from '../fixtures/stockInspection'
import { stockJournalScreens } from '../fixtures/stockJournal'
import { stockJournalLayoutScreens } from '../fixtures/stockJournalLayout'
import { stockNegativeBalanceScreens } from '../fixtures/stockNegativeBalance'
import { stockOpeningScreens } from '../fixtures/stockOpening'
import { stockPickerScreens, stockPickerFormScreens, stockPickerGridScreens } from '../fixtures/stockPicker'
import { stockPrintButtonsScreens } from '../fixtures/stockPrintButtons'
import { stockR7Screens } from '../fixtures/stockR7'
import { stockSheetZ7Screens } from '../fixtures/stockSheetZ7'
import { stockTwoSidesScreens } from '../fixtures/stockTwoSides'
import { stockVoicePanelScreens, stockVoicePostScreens } from '../fixtures/stockVoicePanel'
import { stockWorkbookScreens } from '../fixtures/stockWorkbook'
import { workbookImportScreens } from '../fixtures/workbookImportScreens'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...conclusionScreens,
  ...linesEditorScreens,
  ...lowStockScreens,
  ...officialFormsScreens,
  ...quickCountDocumentScreens,
  ...quickCountFormatScreens,
  ...quickCountScreens,
  ...stockScreens,
  ...stockBalanceHistoryScreens,
  ...stockBalancesLayoutScreens,
  ...stockBalancesShellScreens,
  ...stockBusyScreens,
  ...stockCountScreens,
  ...stockCountDiffScreens,
  ...stockCountPostingScreens,
  ...stockDocumentsScreens,
  ...stockDocumentsEditScreens,
  ...stockDocumentsKeyReuseScreens,
  ...stockDocumentsLayoutScreens,
  ...stockEmptyPickersScreens,
  ...stockInspectionScreens,
  ...stockJournalScreens,
  ...stockJournalLayoutScreens,
  ...stockNegativeBalanceScreens,
  ...stockOpeningScreens,
  ...stockPickerScreens,
  ...stockPickerFormScreens,
  ...stockPickerGridScreens,
  ...stockPrintButtonsScreens,
  ...stockR7Screens,
  ...stockSheetZ7Screens,
  ...stockTwoSidesScreens,
  ...stockVoicePanelScreens,
  ...stockVoicePostScreens,
  ...stockWorkbookScreens,
  ...workbookImportScreens,
]
