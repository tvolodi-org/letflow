// @vitest-environment jsdom
/**
 * T-5459, point 6: the harness screens of the page of a running process.
 *
 * `instance-detail-history` opens the tab «История» with the events of the history, so the table of
 * the history stands on the page at 390 px — the picture that proves the page itself never scrolls
 * sideways. The wrapper of the tab is the item of the grid of the content column (in the product the
 * page itself is that item), so it takes no width of its own: without `min-width: 0` it takes the
 * width of its widest child — the table of 640 px — and the page scrolls sideways on a phone.
 */
import { describe, expect, it } from 'vitest'
import { HARNESS_SCREENS } from '../registry'

const HISTORY_PATH = '/api/v1/instances/inst-detail/history'

describe('T-5459 — the harness screens of the page of a running process', () => {
  it('registers the screen of the tab of the history', () => {
    expect(HARNESS_SCREENS['instance-detail-history']).toBeTruthy()
    expect(HARNESS_SCREENS['instance-detail-history'].initialPath).toBe('/instances/inst-detail')
  })

  it('answers two events of the history, so the table stands on the page', () => {
    const screen = HARNESS_SCREENS['instance-detail-history']
    const route = screen.routes.find((r) => r.match(HISTORY_PATH, 'GET'))
    expect(route).toBeTruthy()

    const reply = route!.reply('default', HISTORY_PATH, undefined)
    const events = reply.body as { event_type: string }[]
    expect(events).toHaveLength(2)
    expect(events[0].event_type).toBe('INSTANCE_STARTED')
  })

  it('answers an empty timeline, so the two screens of the tabs stand apart', () => {
    const screen = HARNESS_SCREENS['instance-detail-history']
    const route = screen.routes.find((r) => r.match('/api/v1/instances/inst-detail/timeline', 'GET'))
    expect(route).toBeTruthy()
    expect(route!.reply('default', '/api/v1/instances/inst-detail/timeline', undefined).body).toEqual({
      items: [],
      next_cursor: null,
      count: 0,
    })
  })
})
