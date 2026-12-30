/** The permission atom of the location writes (REQ-666, screens REQ-671). */
export const LOCATIONS_WRITE = 'LocationsWrite'
/** The permission atom of the org structure writes: who may create the missing org unit (REQ-959). */
export const ORG_STRUCTURE_WRITE = 'OrgStructureWrite'
/** REQ-766: the stock read atom. The screen of the places reads the frozen list of the stock module, so it
 *  asks for the atom of that module. The locations module may not import the stock module (the module
 *  boundary of the eslint config), so the name is carried here; it is the atom of the server's matrix. */
export const STOCK_READ = 'StockRead'
