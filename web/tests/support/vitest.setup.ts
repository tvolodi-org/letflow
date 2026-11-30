/** Runs before every test file (vitest.config.ts). Module state that must not travel from one case to the next. */
import { afterEach } from 'vitest'
import { _resetRequestGate } from '../../src/api/requestGate'

// T-3465: a fetch a case never answers would keep its request slot, and the later cases of the file would queue.
afterEach(() => {
  _resetRequestGate()
})
