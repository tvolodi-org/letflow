/** Runs before every test file (vitest.config.ts). Module state that must not travel from one case to the next. */
import { afterEach } from 'vitest'
import { configure } from '@testing-library/dom'
import { _resetRequestGate } from '../../src/api/requestGate'

// T-5013: the queries of testing-library wait 1000 ms by default (the `asyncUtilTimeout` of its
// config), and `waitFor` and `findBy*` both read it. A banner the server paints after a second
// and a half is missed by a query that gives up after one second, and the red lands in no file of
// the diff of the task that ran it (T-5008 named the hrOrders fixture). 5000 ms is the budget the
// slow files of the tree already ask for per query.
configure({ asyncUtilTimeout: 5000 })

// T-3465: a fetch a case never answers would keep its request slot, and the later cases of the file would queue.
afterEach(() => {
  _resetRequestGate()
})
