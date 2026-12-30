// @vitest-environment jsdom
/** The stock form menu after a PDF refused for the company own template: the line and the Word save at the button. */
import { afterEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { IntlProvider } from 'react-intl'
import { OfficialFormMenu } from '../OfficialFormMenu'

expect.extend(jestDomMatchers)
afterEach(cleanup)

const menu = (save: (() => void) | null) => (
  <IntlProvider locale="en" messages={{}} onError={() => undefined}>
    <OfficialFormMenu forms={['z2']} busyKey={null} onPick={() => undefined} wordOnly={save === null ? null : { save }} />
  </IntlProvider>
)

describe('OfficialFormMenu — Word only', () => {
  it('shows the line and saves the Word file without opening the menu', () => {
    const save = vi.fn()
    render(menu(save))
    expect(screen.getByTestId('own-template-word-only')).toHaveTextContent(
      'This form is printed from a Word template, so it prints as Word (.docx) only.',
    )
    expect(screen.queryByRole('menu')).toBeNull()
    fireEvent.click(screen.getByRole('button', { name: 'Save Word (.docx)' }))
    expect(save).toHaveBeenCalledTimes(1)
  })

  it('draws nothing extra without a refusal', () => {
    render(menu(null))
    expect(screen.queryByTestId('own-template-word-only')).toBeNull()
  })
})
