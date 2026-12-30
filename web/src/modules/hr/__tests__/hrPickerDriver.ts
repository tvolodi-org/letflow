/** How the HR tests drive the shared picker (REQ-971): the field is focused, then a row of its list is
 *  clicked. A picker is named by its field name, which is its test id. */
import { fireEvent, screen, waitFor } from '@testing-library/react'
import { expect } from 'vitest'

export const pickerInput = (name: string) => screen.getByTestId(`${name}-input`) as HTMLInputElement

/** Opens the list of a picker (the field is there first) and returns its input. */
async function open(name: string): Promise<HTMLInputElement> {
  const input = await screen.findByTestId<HTMLInputElement>(`${name}-input`)
  await waitFor(() => expect(input.disabled).toBe(false))
  fireEvent.focus(input)
  return input
}

export async function choose(name: string, value: string): Promise<void> {
  await open(name)
  fireEvent.click(await screen.findByTestId(`${name}-option-${value}`))
}

/** The rows of the open list, as they read (`Name – code`, `code – Name`), after `wanted` is among them. */
export async function optionTexts(name: string, wanted: string): Promise<string[]> {
  const input = await open(name)
  const texts = () =>
    Array.from(document.querySelectorAll(`[data-testid^="${name}-option-"] .lf-ref`)).map(row => row.textContent)
  await waitFor(() => expect(texts()).toContain(wanted))
  const found = texts() as string[]
  fireEvent.keyDown(input, { key: 'Escape' })
  return found
}
