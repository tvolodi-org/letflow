/** How the locations tests drive the shared picker (REQ-969): the field is focused, then a row of its
 *  list is clicked. A picker is named by its field name; its test id is `loc-field-<name>`. */
import { fireEvent, screen, waitFor } from '@testing-library/react'
import { expect } from 'vitest'

export const pickerInput = (name: string) => screen.getByTestId(`loc-field-${name}-input`) as HTMLInputElement

const rows = (name: string) => Array.from(document.querySelectorAll(`[data-testid^="loc-field-${name}-option-"]`))

/** Opens the list of a picker (the field is there first) and returns its input. */
export async function openPicker(name: string): Promise<HTMLInputElement> {
  const input = await screen.findByTestId<HTMLInputElement>(`loc-field-${name}-input`)
  await waitFor(() => expect(input.disabled).toBe(false))
  fireEvent.focus(input)
  return input
}

/** Chooses a record of the open list (the empty choice is the row with the empty id). */
export async function choose(name: string, value: string): Promise<void> {
  await openPicker(name)
  fireEvent.click(await screen.findByTestId(`loc-field-${name}-option-${value}`))
}

/** The ids of the rows of the open list, in order ('' is the empty choice); the list is closed again. */
export async function optionIds(name: string): Promise<string[]> {
  const input = await openPicker(name)
  const ids = rows(name).map((r) => r.getAttribute('data-testid')!.slice(`loc-field-${name}-option-`.length))
  fireEvent.keyDown(input, { key: 'Escape' })
  return ids
}

/** The rows of the open list as they read (the name and the code of the display); the list stays open. */
export function shownRows(name: string): string[] {
  return rows(name).map((r) => r.querySelector('.lf-ref')?.textContent ?? '')
}

/** The parents line of every row of the open list ('' when the row carries none). */
export function parentsLines(name: string): string[] {
  return rows(name).map((r) => r.querySelector('.lf-refpicker__parents')?.textContent ?? '')
}
