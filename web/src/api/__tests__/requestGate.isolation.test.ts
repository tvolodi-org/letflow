/** T-3465: the request gate is module state. A case that leaves fetches unanswered must not hold slots in the next
 *  case: tests/support/vitest.setup.ts resets the gate after every case, for every test file. */
import { afterAll, describe, expect, it, vi } from 'vitest'
import { MAX_IN_FLIGHT, acquireSlot, _resetRequestGate } from '../requestGate'

const stale: Array<() => void> = []

describe('request gate isolation between cases', () => {
  afterAll(() => {
    vi.useRealTimers()
  })

  it('a case fills every slot, queues one more request and never releases', () => {
    vi.useFakeTimers()
    for (let i = 0; i < MAX_IN_FLIGHT; i += 1) stale.push(acquireSlot(false) as () => void)
    void acquireSlot(false)
    expect(acquireSlot(true)).toBeInstanceOf(Promise)
  })

  it('the next case gets every slot at once, whatever the earlier one left behind', async () => {
    // The old queue timers and late releases must not change the count of this case.
    await vi.runAllTimersAsync()
    stale.forEach((release) => release())
    for (let i = 0; i < MAX_IN_FLIGHT; i += 1) expect(typeof acquireSlot(false)).toBe('function')
    expect(acquireSlot(false)).toBeInstanceOf(Promise)
    _resetRequestGate()
  })
})
