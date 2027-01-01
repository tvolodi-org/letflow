// @vitest-environment jsdom
/** REQ-961: the helper of the form — the fields that are missing a value, the first wrong field (the one
 *  that gets the focus) and the count of the fields the form declares. */
import { afterEach, describe, expect, it } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import { act, cleanup, render, renderHook } from '@testing-library/react'
import { useRef } from 'react'
import { useFormRequired, fieldErrorText, type RequiredField } from '../formRequired'

expect.extend(jestDomMatchers)
afterEach(cleanup)

const FIELDS: RequiredField[] = [
  { name: 'code', label: 'Code', required: true },
  { name: 'name', label: 'Name', required: true },
  { name: 'parent', label: 'Parent', required: false },
]

describe('useFormRequired', () => {
  it('the count of the fields of the form is the count of the list it holds', () => {
    const { result } = renderHook(() => useFormRequired(FIELDS, { code: 'A', name: 'B', parent: '' }))
    expect(result.current.count).toBe(3)
    expect(result.current.requiredCount).toBe(2)
    expect(result.current.optionalCount).toBe(1)
  })

  it('names the fields that are missing a value and the first wrong one', () => {
    const { result } = renderHook(() => useFormRequired(FIELDS, { code: '', name: 'B', parent: '' }))
    expect(result.current.missing.map((f) => f.name)).toEqual(['code'])
    expect(result.current.firstWrong?.name).toBe('code')
    expect(result.current.firstWrong?.label).toBe('Code')
  })

  it('a filled required field is not missing; an optional field never is', () => {
    const { result } = renderHook(() => useFormRequired(FIELDS, { code: 'A', name: 'B', parent: '' }))
    expect(result.current.missing).toEqual([])
    expect(result.current.firstWrong).toBeUndefined()
  })

  it('the word optional belongs to an optional field only while the form holds more required fields', () => {
    const more = renderHook(() => useFormRequired(FIELDS, { code: '', name: '', parent: '' }))
    expect(more.result.current.mostRequired).toBe(true)
    expect(more.result.current.optionalFor('parent')).toBe(true)
    expect(more.result.current.optionalFor('code')).toBe(false)

    const fewer = renderHook(() =>
      useFormRequired(
        [
          { name: 'code', label: 'Code', required: true },
          { name: 'a', label: 'A', required: false },
          { name: 'b', label: 'B', required: false },
        ],
        { code: '', a: '', b: '' },
      ),
    )
    expect(fewer.result.current.mostRequired).toBe(false)
    expect(fewer.result.current.optionalFor('a')).toBe(false)
  })

  it('the error of a missing field names the field and carries the reason', () => {
    const { result } = renderHook(() => useFormRequired(FIELDS, { code: '', name: 'B', parent: '' }))
    // before the press the field carries no error of its own
    expect(result.current.errorFor('code')).toBeUndefined()
    let maySend = true
    act(() => {
      maySend = result.current.check()
    })
    expect(maySend).toBe(false)
    expect(result.current.attempted).toBe(true)
    expect(result.current.errorFor('code')).toBe('Code: enter a value')
    // the reason the server gave stands behind the label too
    expect(result.current.errorFor('name', 'A value is not valid.')).toBe('Name: A value is not valid.')
  })

  it('a form without a wrong field may be sent', () => {
    const { result } = renderHook(() => useFormRequired(FIELDS, { code: 'A', name: 'B', parent: '' }))
    expect(result.current.check()).toBe(true)
    expect(result.current.attempted).toBe(false)
  })

  it('the press moves the focus to the control of the first wrong field', () => {
    function Form() {
      const ref = useRef<HTMLFormElement>(null)
      const rule = useFormRequired(FIELDS, { code: '', name: 'B', parent: '' }, ref)
      return (
        <form ref={ref}>
          <input name="code" />
          <input name="name" />
          <button type="button" onClick={() => rule.check()}>
            save
          </button>
        </form>
      )
    }
    render(<Form />)
    const code = document.querySelector('input[name="code"]') as HTMLInputElement
    expect(document.activeElement).not.toBe(code)
    document.querySelector('button')?.click()
    expect(document.activeElement).toBe(code)
  })

  it('the error of a field is the label in front of the reason', () => {
    expect(fieldErrorText('Name', 'enter a value')).toBe('Name: enter a value')
  })

  it('T-5435: a field whose length the field limits says what is allowed', () => {
    const limited: RequiredField[] = [{ name: 'name', label: 'Name', required: true, maxLength: 200 }]
    const { result } = renderHook(() => useFormRequired(limited, { name: '' }))
    act(() => {
      result.current.check()
    })
    // the limit comes from the field that declares it, not from a second list of limits
    expect(result.current.errorFor('name')).toBe('Name: enter 1 to 200 characters')
  })
})
