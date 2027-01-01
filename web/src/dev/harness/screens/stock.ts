/** The screens of the stock area of the harness (T-5440). One file per module: a new screen of this
 *  area is registered here, next to the fixture that draws it, and no other file of the harness
 *  changes.
 *  They belong to the `stock` module: the documents, the balances, the journal, the counts, the quick
 *  counts, the workbook import and the official forms of the stock.
 */
import { officialFormsScreens } from '../fixtures/officialForms'
import { stockSheetZ7Screens } from '../fixtures/stockSheetZ7'
import { stockR7Screens } from '../fixtures/stockR7'
import { stockScreens } from '../fixtures/stock'
import { stockBalanceHistoryScreens } from '../fixtures/stockBalanceHistory'
import { stockBalancesLayoutScreens } from '../fixtures/stockBalancesLayout'
import { stockBalancesShellScreens } from '../fixtures/stockBalancesShell'
import { stockJournalScreens } from '../fixtures/stockJournal'
import { stockJournalLayoutScreens } from '../fixtures/stockJournalLayout'
import { stockDocumentsScreens } from '../fixtures/stockDocuments'
import { stockDocumentsEditScreens } from '../fixtures/stockDocumentsEdit'
import { stockDocumentsKeyReuseScreens } from '../fixtures/stockDocumentsKeyReuse'
import { linesEditorScreens } from '../fixtures/linesEditor'
import { phoneLayoutT5428Screens } from '../fixtures/phoneLayoutT5428'
import { phoneGoodsT5636Screens } from '../fixtures/phoneGoodsT5636'
import { stockDocumentsLayoutScreens } from '../fixtures/stockDocumentsLayout'
import { stockPrintButtonsScreens } from '../fixtures/stockPrintButtons'
import { stockTwoSidesScreens } from '../fixtures/stockTwoSides'
import { stockOpeningScreens } from '../fixtures/stockOpening'
import { stockCountScreens } from '../fixtures/stockCounts'
import { stockCountDiffScreens } from '../fixtures/stockCountsDiff'
import { stockCountPostingScreens } from '../fixtures/stockCountsPosting'
import { stockWorkbookScreens } from '../fixtures/stockWorkbook'
import { stockNegativeBalanceScreens } from '../fixtures/stockNegativeBalance'
import { quickCountScreens } from '../fixtures/quickCountScreens'
import { workbookImportScreens } from '../fixtures/workbookImportScreens'
import { quickCountDocumentScreens } from '../fixtures/quickCountDocumentScreens'
import { quickCountFormatScreens } from '../fixtures/quickCountFormats'
import { stockBusyScreens } from '../fixtures/stockBusy'
import { stockVoicePanelScreens, stockVoicePostScreens } from '../fixtures/stockVoicePanel'
import { stockPickerScreens, stockPickerFormScreens, stockPickerGridScreens } from '../fixtures/stockPicker'
import { lowStockScreens } from '../fixtures/lowStockScreens'
import { conclusionScreens } from '../fixtures/conclusionScreens'
import { stockEmptyPickersScreens } from '../fixtures/stockEmptyPickers'
import { stockInspectionScreens } from '../fixtures/stockInspection'
import { stockBalancesPickerScreens } from '../fixtures/stockBalancesPicker'
import { own } from './frame'
import type { HarnessScreen } from '../types'

export const moduleScreens: HarnessScreen[] = [
  ...officialFormsScreens,
  ...stockSheetZ7Screens,
  ...stockR7Screens.map((s): HarnessScreen => (s.name === 'stock-r7-banner-menu' ? { ...s, frame: 'none' } : s)),
  ...stockScreens,
  ...stockBalanceHistoryScreens,
  ...stockBalancesLayoutScreens,
  ...own(stockBalancesShellScreens),
  ...stockJournalScreens,
  ...own(stockJournalLayoutScreens),
  ...stockDocumentsScreens,
  ...stockDocumentsEditScreens,
  ...stockDocumentsKeyReuseScreens,
  ...linesEditorScreens,
  ...own(stockDocumentsLayoutScreens, (n) => n === 'stock-docs-shell'),
  ...stockPrintButtonsScreens,
  ...stockTwoSidesScreens,
  ...stockOpeningScreens,
  ...stockCountScreens,
  ...stockCountDiffScreens,
  ...stockCountPostingScreens,
  ...stockWorkbookScreens,
  ...stockNegativeBalanceScreens,
  ...quickCountScreens,
  ...workbookImportScreens,
  ...quickCountDocumentScreens,
  ...quickCountFormatScreens,
  ...stockBusyScreens,
  ...stockVoicePanelScreens,
  ...stockPickerScreens,
  ...stockPickerFormScreens,
  ...stockPickerGridScreens,
  ...stockVoicePostScreens,
  ...lowStockScreens,
  ...conclusionScreens,
  ...stockEmptyPickersScreens,
  ...stockInspectionScreens,
  // the phone layout of the stock pages (T-5428): the header menu open, the sheet of the filters and the
  // lines of a document as cards. They are states of the screens of the documents and of the lines above,
  // so they belong to this module.
  ...phoneLayoutT5428Screens,
  ...stockBalancesPickerScreens,
  ...phoneGoodsT5636Screens,
]
