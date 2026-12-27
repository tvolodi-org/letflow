// @vitest-environment jsdom
/** REQ-961: the summary of a long form — one entry per wrong field at the top of the form, each entry
 *  moving the focus to the control of its own field. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { cleanup, fireEvent, render, renderHook, screen } from '@testing-library/react'
import { useRef } from 'react'
import { FormErrorSummary } from '../FormErrorSummary'
import { formMessages, useSummaryTitle } from '../formMessages'

expect.extend(jestDomMatchers)
afterEach(cleanup)

function Summary(props: { errors: { name: string; text: string }[] }) {
  const ref = useRef<HTMLFormElement>(null)
  return (
    <form ref={ref}>
      <FormErrorSummary title="Fix 2 fields to save" errors={props.errors} formRef={ref} />
      <input name="code" id="code-control" />
      <input name="name" id="name-control" />
    </form>
  )
}

describe('FormErrorSummary', () => {
  it('draws the title and one entry per wrong field', () => {
    render(<Summary errors={[{ name: 'code', text: 'Code: enter a value' }, { name: 'name', text: 'Name: enter a value' }]} />)
    const summary = screen.getByTestId('form-error-summary')
    expect(summary).toHaveAttribute('role', 'alert')
    expect(summary).toHaveTextContent('Fix 2 fields to save')
    expect(screen.getByText('Code: enter a value')).toBeInTheDocument()
    expect(screen.getByText('Name: enter a value')).toBeInTheDocument()
  })

  it('an entry carries the id of its own control as its href and moves the focus to it', () => {
    render(<Summary errors={[{ name: 'name', text: 'Name: enter a value' }]} />)
    const link = screen.getByText('Name: enter a value')
    expect(link).toHaveAttribute('href', '#name-control')
    fireEvent.click(link)
    expect(document.activeElement).toBe(document.getElementById('name-control'))
  })

  it('draws nothing when no field is wrong', () => {
    render(<Summary errors={[]} />)
    expect(screen.queryByTestId('form-error-summary')).toBeNull()
  })

  it('the title of the summary holds the count in the three languages (one shape)', () => {
    // the count stands in the title of every language, so the three titles have one shape
    for (const locale of ['en', 'ru', 'kk'] as const) {
      expect(formMessages[locale].summaryTitle).toContain('{n}')
    }
    const { result } = renderHook(() => useSummaryTitle(3, 'ru'))
    expect(result.current).toBe('Исправьте 3 полей, чтобы сохранить')
    const en = renderHook(() => useSummaryTitle(3, 'en'))
    expect(en.result.current).toBe('Fix 3 fields to save')
    const kk = renderHook(() => useSummaryTitle(3, 'kk'))
    expect(kk.result.current).toContain('3')
  })
})
