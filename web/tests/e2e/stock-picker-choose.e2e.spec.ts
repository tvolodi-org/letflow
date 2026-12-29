/**
 * T-5333 (REQ-965): the GATE B helper `choose` drives the shared search-and-choose picker of REQ-964.
 *
 * The stock family no longer draws a native list: the department, the place, the responsible and the
 * counterparty of a document are the shared picker (a combobox whose list stands in a portal at the
 * end of the body). The specs of the stock family pick a record through `choose`
 * (tests/e2e/support/gateB.ts), so the helper drives the picker the way a user drives it: the term
 * is typed into the field and the option of the list is clicked.
 *
 * This file proves the helper against the REAL picker of the product through the harness (no backend,
 * no IdP): the harness screens carry the real document form, the real side group and the real lines
 * grid with fixture records. The cases live in `tests/e2e/support/stockPickerHarness.ts`, because
 * the CI job of the stock family runs them too (gate-b-stock.e2e.spec.ts is the spec it lists).
 */
import { registerStockPickerHarness } from './support/stockPickerHarness'

registerStockPickerHarness()
