// @vitest-environment jsdom
/** T-5110 — the shared date field: the control names the hint of the screen with aria-describedby. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, render, screen } from '@testing-library/react'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { DateField } from '../DateField'

expect.extend(jestDomMatchers)

afterEach(() => {
  cleanup()
  useUiLocaleStore.getState().reloadFromEnvironment()
})

describe('DateField', () => {
  it('the control is described by the hint the screen names', () => {
    render(
      <>
        <DateField label="As of" describedBy="as-of-hint" value="2026-11-03" onChange={() => {}} />
        <span className="lf-hint" id="as-of-hint">Balance at the end of the chosen day</span>
      </>,
    )
    expect(screen.getByLabelText('As of')).toHaveAccessibleDescription('Balance at the end of the chosen day')
  })

  it('the error is described as well, and the control is marked invalid', () => {
    render(
      <>
        <DateField
          label="As of"
          describedBy="as-of-hint"
          value="2026-11-03"
          error="The day cannot be in the future."
          onChange={() => {}}
        />
        <span className="lf-hint" id="as-of-hint">Balance at the end of the chosen day</span>
      </>,
    )
    const input = screen.getByLabelText('As of')
    expect(input).toHaveAttribute('aria-invalid', 'true')
    expect(input).toHaveAccessibleDescription(/Balance at the end of the chosen day/)
    expect(input).toHaveAccessibleDescription(/The day cannot be in the future\./)
  })

  it('a required field says so on the control (T-5114: the wiring of a plain form input is kept)', () => {
    render(<DateField label="As of" value="" required onChange={() => {}} />)
    expect(screen.getByLabelText('As of')).toHaveAttribute('aria-required', 'true')
  })
})
