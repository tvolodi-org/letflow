// @vitest-environment jsdom
/** T-5425 (rule 27): the full date of a day in the stacked (phone) calendar is shown in the format of the language. */
import { afterEach, describe, expect, it } from 'vitest'
import { act, cleanup, render } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { CalendarGrid } from '../CalendarGrid'

afterEach(() => {
  cleanup()
  act(() => useUiLocaleStore.getState().setLocale('en'))
})

describe('CalendarGrid shown date', () => {
  it.each([
    ['en', '2026-12-07'],
    ['ru', '07-12-2026'],
    ['kk', '07-12-2026'],
  ] as const)('%s', (locale, shown) => {
    act(() => useUiLocaleStore.getState().setLocale(locale))
    const { container } = render(
      <CalendarGrid month="2026-12" week="2026-12-07" weekdayLabels={['1', '2', '3', '4', '5', '6', '7']} label="c" renderDay={() => null} />,
    )
    expect(container.querySelector('.lf-calendar__num-full')?.textContent).toBe(shown)
  })
})
