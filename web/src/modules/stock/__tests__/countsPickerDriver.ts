/** How the count tests drive the shared picker (REQ-968): the field is focused, then a row of its
 *  list is clicked. A picker is named by its field name; its test id is `count-field-<name>`. */
import { fireEvent, screen, waitFor } from '@testing-library/react'
import { expect } from 'vitest'

export const pickerInput = (name: string) => screen.getByTestId(`count-field-${name}-input`) as HTMLInputElement

const rows = (name: string) => Array.from(document.querySelectorAll(`[data-testid^="count-field-${name}-option-"]`))

/** Opens the list of a picker (the field is there first) and returns its input. The list is drawn
 *  when the options arrive, so the call waits for the rows; a picker whose list holds nothing passes
 *  `{ rows: false }` and waits for its own state instead. */
export async function openPicker(name: string, opts: { rows?: boolean } = {}): Promise<HTMLInputElement> {
  const input = await screen.findByTestId<HTMLInputElement>(`count-field-${name}-input`)
  await waitFor(() => expect(input.disabled).toBe(false))
  fireEvent.focus(input)
  if (opts.rows !== false) await waitFor(() => expect(rows(name).length).toBeGreaterThan(0))
  return input
}

/** Chooses a record of the open list (the empty choice is the row with the empty id). */
export async function choose(name: string, value: string): Promise<void> {
  await openPicker(name)
  fireEvent.click(await screen.findByTestId(`count-field-${name}-option-${value}`))
}

/** Types a term into the field of a picker: the list narrows to the matches of the term. */
export async function typeTerm(name: string, term: string): Promise<HTMLInputElement> {
  const input = await openPicker(name)
  fireEvent.change(input, { target: { value: term } })
  return input
}

/** The ids of the rows of the open list, in order ('' is the empty choice); the list is closed again. */
export async function optionIds(name: string): Promise<string[]> {
  const input = await openPicker(name)
  const ids = rows(name).map((r) => r.getAttribute('data-testid')!.slice(`count-field-${name}-option-`.length))
  fireEvent.keyDown(input, { key: 'Escape' })
  return ids
}

/** The rows of the open list as they read (the name and the code of the display). */
export function shownRows(name: string): string[] {
  return rows(name).map((r) => r.querySelector('.lf-ref')?.textContent ?? '')
}

/** The parents line of every row of the open list ('' when the row carries none). */
export function parentsLines(name: string): string[] {
  return rows(name).map((r) => r.querySelector('.lf-refpicker__parents')?.textContent ?? '')
}
