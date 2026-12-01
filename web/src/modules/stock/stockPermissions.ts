/** The permission atom of the stock reads (REQ-687; screens REQ-724). */
export const STOCK_READ = 'StockRead'
/** Save, discard, issue and retry posting of a stock document (REQ-712, REQ-713). */
export const STOCK_POST = 'StockPost'
/** Reverse and cancel of a stock document (REQ-713). */
export const STOCK_REVERSE = 'StockReverse'
/** Write atoms of the count order (REQ-700) and the count sheet (REQ-701); screens REQ-702. */
export const STOCK_COUNT_ORDER = 'StockCountOrder'
export const STOCK_COUNT_RECORD = 'StockCountRecord'
/** Submit and approve a quick count (REQ-854/REQ-855); held by the storekeeper since stock 0.22.0 (T-2239). */
export const STOCK_QUICK_COUNT = 'StockQuickCount'
/** The Excel load of a balances workbook (REQ-885): administrators only, not the storekeeper (T-2239). */
export const STOCK_WORKBOOK_APPLY = 'StockWorkbookApply'
/** The inspection of an issued receipt (T-3454): the atom of `POST /inspections` (administrators only, not the
 *  storekeeper). */
export const STOCK_INSPECT = 'StockInspect'
