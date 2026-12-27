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
/** REQ-949: the inspection of an issued receipt (the form of the web and the route of the server). The atom
 *  exists on the server (priv/modules/stock/access.json) and is held by the administrators only; the web
 *  carries the name of it here. */
export const STOCK_INSPECT = 'StockInspect'
/** REQ-959: the atoms of the screens the stock document form links to (the department, the place, the employee).
 *  The stock module may not import the org and the locations module (the module boundary of the eslint config),
 *  so the atoms of those screens are named here; they are the atoms of the server's matrix. */
export const ORG_STRUCTURE_WRITE = 'OrgStructureWrite'
export const LOCATIONS_WRITE = 'LocationsWrite'
export const ORG_EMPLOYEES_WRITE = 'OrgEmployeesWrite'
