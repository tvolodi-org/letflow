/** How the balances tests drive the shared search-and-choose picker of REQ-968: the field is focused,
 *  then a row of its list is clicked. A picker is named by its test id (`balance-filter-<name>`). */
import { fireEvent, screen, waitFor, within } from '@testing-library/react'
import { expect } from 'vitest'

/** The four filters of the balances screen that are the shared picker (the lot keeps the plain list). */
export const FILTERS = {
  item: 'item',
  location: 'location',
  'org-unit': 'org-unit',
  responsible: 'responsible',
} as const

export type FilterName = keyof typeof FILTERS

/** The input of a filter: the combobox of the shared picker. */
export const pickerInput = (name: string) => screen.getByTestId(`balance-filter-${name}-input`) as HTMLInputElement

const rows = (name: string) =>
  Array.from(document.querySelectorAll(`[data-testid^="balance-filter-${name}-option-"]`))

/** Opens the list of a picker (the field is there first) and returns its input. The list is drawn when the
 *  options arrive, so the call waits for the rows; a picker whose list holds nothing passes
 *  `{ rows: false }` and waits for its own state instead. */
export async function openPicker(name: string, opts: { rows?: boolean } = {}): Promise<HTMLInputElement> {
  const input = await screen.findByTestId<HTMLInputElement>(`balance-filter-${name}-input`)
  await waitFor(() => expect(input.disabled).toBe(false))
  fireEvent.focus(input)
  if (opts.rows !== false) await waitFor(() => expect(rows(name).length).toBeGreaterThan(0))
  return input
}

/** Chooses a record of the open list by its id (the empty choice is the row with the empty id). */
export async function choose(name: string, value: string): Promise<void> {
  await openPicker(name)
  fireEvent.click(await screen.findByTestId(`balance-filter-${name}-option-${value}`))
}

/** Chooses a record of the open list by the text the person reads (the name of the record or its code). */
export async function chooseByText(name: string, text: string): Promise<void> {
  await openPicker(name)
  const row = await waitFor(() => {
    const found = rows(name).find((r) => (r.textContent ?? '').includes(text))
    expect(found).toBeTruthy()
    return found as HTMLElement
  })
  fireEvent.click(row)
}

/** Chooses a record of the filter whose field carries this label: the label of the screen names the
 *  field (in the language of the screen), the field names its picker (its test id). A screen test that
 *  picks a record of a filter says the label the person reads, so the test works in every language.
 *
 *  The four filters that hold a record are the shared picker (a combobox whose list stands in a
 *  portal); the lot keeps the plain list (a native select). The helper reads the control the label
 *  names and drives it the way that control is driven: the row of the list of the picker is clicked,
 *  the option of the native list is selected. */
export async function chooseByLabel(label: string, text: string): Promise<void> {
  const control = await waitFor(() => {
    const found = screen.getAllByLabelText(label).find((el) => el.getAttribute('role') === 'combobox' || el.tagName === 'SELECT')
    expect(found).toBeTruthy()
    return found as HTMLInputElement | HTMLSelectElement
  })
  if (control.getAttribute('role') !== 'combobox') {
    const option = within(control as HTMLSelectElement).getByRole('option', { name: text })
    fireEvent.change(control, { target: { value: (option as HTMLOptionElement).value } })
    return
  }
  const testId = control.getAttribute('data-testid') ?? ''
  const name = testId.replace(/^balance-filter-/, '').replace(/-input$/, '')
  await chooseByText(name, text)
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
  const ids = rows(name).map((r) => r.getAttribute('data-testid')!.slice(`balance-filter-${name}-option-`.length))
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
