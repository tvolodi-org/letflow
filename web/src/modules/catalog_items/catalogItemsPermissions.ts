/** The permission atom of the catalog_items module writes (REQ-673). */
export const CATALOG_LOTS_WRITE = 'CatalogLotsWrite'
/** The stock read atom: the Items screen reads stock balances and movements (Related, History). The string only;
 *  this module imports nothing from the stock module. */
export const STOCK_READ_ATOM = 'StockRead'
/** The atom of the Items create form (REQ-963; the server route is REQ-962). Held by PLATFORM_ADMIN and TENANT_ADMIN;
 *  the screen draws the New item button only for a holder (D-279: access only through roles and permissions). */
export const CATALOG_ITEMS_WRITE = 'CatalogItemsWrite'
