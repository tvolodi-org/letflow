/** How the assets tests drive the shared picker (REQ-970): the field is focused, then a row of its list is clicked. */
import { fireEvent, screen, waitFor } from '@testing-library/react'
import { expect } from 'vitest'

export const pickerInput = (testId: string) => screen.getByTestId(`${testId}-input`) as HTMLInputElement

export async function openPicker(testId: string): Promise<HTMLInputElement> {
  const input = await screen.findByTestId<HTMLInputElement>(`${testId}-input`)
  await waitFor(() => expect(input.disabled).toBe(false))
  fireEvent.focus(input)
  return input
}

export async function choose(testId: string, value: string): Promise<void> {
  await openPicker(testId)
  fireEvent.click(await screen.findByTestId(`${testId}-option-${value}`))
}

/** The rows of the open list as they read, without the parents line; the list stays open. */
export const shownRows = (testId: string): string[] =>
  Array.from(document.querySelectorAll(`[data-testid^="${testId}-option-"]`)).map((r) => r.querySelector('.lf-ref')!.textContent ?? '')
