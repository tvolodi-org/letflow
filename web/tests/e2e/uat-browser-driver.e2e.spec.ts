/** T-4348 (BP-PLATFORM-48): the generic driver of the browser scenario format (docs/bp/uat-browser-scenario-format.md).
 *  Reads the file(s) of UAT_BROWSER_SCENARIO_FILE (blank-separated, under test/uat/browser/) and plays them on QA in a
 *  real browser; the logic lives in tests/e2e/uat-browser/. NOT run by any CI job and never against QA by a test: the real
 *  run is the operator's, through the leg (project/scripts/uat_browser.sh of the team repository).
 *    QA_STORAGE_STATE=/abs/state.json UAT_BROWSER_SCENARIO_FILE=test/uat/browser/<file>.json E2E_NO_WEBSERVER=1 \
 *      npx playwright test tests/e2e/uat-browser-driver.e2e.spec.ts --config=playwright.config.ts
 *  Without the file variable or the saved state it is skipped. */
import { registerDriver } from './uat-browser/driver'

registerDriver()
