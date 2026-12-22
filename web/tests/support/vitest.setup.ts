/** Runs before every test file (vitest.config.ts). Module state that must not travel from one case to the next. */
import { afterEach } from 'vitest'
import { configure } from '@testing-library/react'
import { _resetRequestGate } from '../../src/api/requestGate'

// T-5005: `waitFor` and `findBy*` give up after 1000 ms by default - a budget SHORTER than the test that calls
// them, so on a loaded host the element arrives a moment later and the wait gives up before the element is
// there. The budget of the test is the one that counts (vitest.config.ts), so the wait gets the same one.
configure({ asyncUtilTimeout: 15000 })

// T-3465: a fetch a case never answers would keep its request slot, and the later cases of the file would queue.
afterEach(() => {
  _resetRequestGate()
})
