/** The permission atoms of the assets module screens. The server stays the authority (REQ-750, C8, C10, C11); the SPA
 *  only hides what the user's access does not list. */
export const ASSETS_CARD_WRITE = 'AssetsCardWrite'
/** Reads: the documents list and view, balances and movements (C8, C10). */
export const ASSETS_READ = 'AssetsRead'
/** Issue and discard of a draft document (C10). */
export const ASSETS_POST = 'AssetsPost'
/** Reverse of a posted document (C11). */
export const ASSETS_REVERSE = 'AssetsReverse'
/** Asset count (REQ-816..822): order, issue and cancel (K7a) / sheet entries and signing (K7b, K7c). */
export const ASSETS_COUNT_ORDER = 'AssetsCountOrder'
export const ASSETS_COUNT_RECORD = 'AssetsCountRecord'
/** The settings screen (T-4249, D-269 A9): whoever may manage modules sets the six module settings. */
export const MODULES_MANAGE = 'ModulesManage'
