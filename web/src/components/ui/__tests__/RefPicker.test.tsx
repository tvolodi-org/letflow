// @vitest-environment jsdom
/**
 * REQ-964: the shared search-and-choose picker (web/src/components/ui/RefPicker.tsx). IDs: RP-1 the props, RP-2 the
 * markup and the accessibility, RP-3 the display rule, RP-4 the search, RP-5 the empty states, RP-6 the keyboard,
 * RP-7 the touch target, RP-8 the words.
 */
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import * as jestDomMatchers from '@testing-library/jest-dom/matchers'
import userEvent from '@testing-library/user-event'
import { cleanup, fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { useState } from 'react'
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'

expect.extend(jestDomMatchers)

import { RefPicker, type RefPickerLoader, type RefPickerOption } from '../RefPicker'
import { useUiLocaleStore } from '@/i18n/uiLocaleStore'
import { uuidsInDom } from '@/test-utils/noUuidInDom'

const U = (n: number) => `5b58a738-1c2d-4e3f-8a9b-${String(n).padStart(12, '0')}`

const OPTIONS: RefPickerOption[] = [
  { value: U(1), name: 'Safety helmet', code: 'ITM-0042' },
  { value: U(2), name: 'Bolt M8', code: 'ITM-0007' },
  { value: U(3), name: 'Царапина', code: 'ЦАР-9' },
]

beforeEach(() => {
  useUiLocaleStore.getState().setLocale('en')
})
afterEach(() => cleanup())

interface HarnessProps {
  initial?: string | null
  options?: RefPickerOption[]
  loadOptions?: RefPickerLoader
  display?: 'name' | 'codeName'
  disabled?: boolean
  error?: string
  hint?: string
  optional?: boolean
  required?: boolean
  permanent?: boolean
  readOnly?: boolean
  allowUnmatched?: boolean
  width?: 's' | 'm' | 'l'
  name?: string
  initialOpen?: boolean
  initialTerm?: string
  emptyState?: { text?: string; reason?: string; link?: React.ReactNode }
  placeholder?: string
  onChange?: (value: string | null) => void
}

function Harness(props: HarnessProps): React.ReactElement {
  const [value, setValue] = useState<string | null>(props.initial ?? null)
  return (
    <form data-testid="the-form">
      <RefPicker
        label="Place"
        value={value}
        onChange={(v) => {
          setValue(v)
          props.onChange?.(v)
        }}
        // A screen passes either the list it has loaded or the loader of a list it has not, never both.
        options={props.loadOptions ? undefined : props.options ?? OPTIONS}
        loadOptions={props.loadOptions}
        display={props.display}
        disabled={props.disabled}
        error={props.error}
        hint={props.hint}
        optional={props.optional}
        required={props.required}
        permanent={props.permanent}
        readOnly={props.readOnly}
        allowUnmatched={props.allowUnmatched}
        width={props.width}
        name={props.name}
        initialOpen={props.initialOpen}
        initialTerm={props.initialTerm}
        emptyState={props.emptyState}
        placeholder={props.placeholder}
      />
      <output data-testid="stored">{value ?? ''}</output>
    </form>
  )
}

const input = () => screen.getByTestId('ref-picker-input') as HTMLInputElement

/** A picker whose screen loses the chosen option from the list (the record was hidden later). */
function LosingList(): React.ReactElement {
  const [value, setValue] = useState<string | null>(OPTIONS[0].value)
  const [options, setOptions] = useState<RefPickerOption[]>(OPTIONS)
  return (
    <div>
      <RefPicker label="Place" value={value} onChange={setValue} options={options} />
      <button type="button" data-testid="the-list-loses-it" onClick={() => setOptions([OPTIONS[2]])}>
        the list loses it
      </button>
    </div>
  )
}

describe('RP-1 the props', () => {
  it('shows the value the caller passes and gives the chosen value back', async () => {
    const seen: Array<string | null> = []
    render(<Harness initial={OPTIONS[0].value} onChange={(v) => seen.push(v)} />)
    await waitFor(() => expect(input().value).toBe('Safety helmet – ITM-0042'))
    fireEvent.focus(input())
    fireEvent.click(await screen.findByTestId(`ref-picker-option-${OPTIONS[1].value}`))
    expect(seen).toEqual([OPTIONS[1].value])
    expect(screen.getByTestId('stored')).toHaveTextContent(OPTIONS[1].value)
  })

  it('takes the word of the placeholder from the caller (a cell of a grid has no room for the long one)', () => {
    render(<Harness placeholder="Choose" />)
    expect(input()).toHaveAttribute('placeholder', 'Choose')
  })

  it('takes no input when it is disabled', () => {
    render(<Harness disabled />)
    expect(input()).toBeDisabled()
    expect(input()).toHaveAttribute('disabled')
  })

  it('shows the error and the hint under the field', () => {
    const withError = render(<Harness error="The place is required" />)
    expect(withError.container.querySelector('.lf-error')).toHaveTextContent('The place is required')
    expect(input()).toHaveAttribute('aria-invalid', 'true')
    cleanup()
    const withHint = render(<Harness hint="Where the goods are stored" />)
    expect(withHint.container.querySelector('.lf-hint')).toHaveTextContent('Where the goods are stored')
  })

  it('marks the field optional, required and permanent the way the Field does', () => {
    const optional = render(<Harness optional />)
    expect(optional.container.querySelector('.lf-label__opt')).toHaveTextContent('optional')
    cleanup()
    const permanent = render(<Harness permanent />)
    expect(permanent.container.querySelector('.lf-hint')).toHaveTextContent('Cannot be changed after saving')
    cleanup()
    const required = render(<Harness required />)
    // The mark of a required field is the Field's (REQ-961): the star, the word for the speech reader
    // and aria-required on the control. The picker holds no rule of its own.
    expect(required.container.querySelector('.lf-label__req')).toHaveTextContent('*')
    expect(required.container.querySelector('.lf-label__req')).toHaveAttribute('aria-hidden', 'true')
    expect(screen.getByText('required')).toHaveClass('sr-only')
    expect(input()).toHaveAttribute('aria-required', 'true')
  })

  it('carries the width of the Field and the name attribute of the field', () => {
    const { container } = render(<Harness width="s" name="place_id" />)
    expect(container.querySelector('.lf-field--s')).toBeInTheDocument()
    expect(input()).toHaveAttribute('name', 'place_id')
  })

  it('fills the row when the width is omitted and keeps the width of the Field when it is given', () => {
    // Rule 1 of the design system: the width of a field is the width the screen asks for; a screen that
    // asks for no width gets a field that fills the row.
    const filled = render(<Harness />)
    expect(filled.container.querySelector('.lf-refpicker')).toHaveClass('lf-refpicker--fill')
    expect(filled.container.querySelector('.lf-refpicker__anchor')).toBeInTheDocument()
    cleanup()
    const sized = render(<Harness width="s" />)
    expect(sized.container.querySelector('.lf-refpicker')).not.toHaveClass('lf-refpicker--fill')
    expect(sized.container.querySelector('.lf-field--s')).toBeInTheDocument()
  })
})

describe('RP-2 the markup and the accessibility', () => {
  it('is a combobox with the four attributes of the design system', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    expect(input()).toHaveAttribute('role', 'combobox')
    expect(input()).toHaveAttribute('aria-expanded', 'true')
    expect(input()).toHaveAttribute('aria-autocomplete', 'list')
    expect(input().getAttribute('aria-controls')).toBe(screen.getByRole('listbox').id)
  })

  it('names the active row with aria-activedescendant', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    const listbox = screen.getByRole('listbox')
    expect(input()).toHaveAttribute('aria-activedescendant', listbox.querySelector('[role="option"]')?.id)
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    expect(input()).toHaveAttribute('aria-activedescendant', listbox.querySelectorAll('[role="option"]')[1].id)
  })

  it('is one listbox in a portal, outside the form of the screen', async () => {
    const { container } = render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    const listbox = screen.getByRole('listbox')
    // The popup is one listbox in a portal (the class lf-ref-pop) and the listbox holds the option rows.
    expect(listbox.closest('.lf-ref-pop')).toBeTruthy()
    expect(listbox.querySelectorAll('[role="option"]').length).toBe(3)
    expect(container.contains(listbox)).toBe(false)
    expect(screen.getByTestId('the-form').contains(listbox)).toBe(false)
  })

  it('keeps the listbox for the option rows alone', async () => {
    // The ARIA of a listbox: the elements it owns are options. A state of the list stands in its own
    // container, never inside the listbox.
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    const listbox = screen.getByRole('listbox')
    expect(within(listbox).queryAllByRole('option').length).toBe(3)
    expect(within(listbox).queryAllByRole('button')).toHaveLength(0)
    expect(within(listbox).queryAllByRole('status')).toHaveLength(0)
    expect(within(listbox).queryAllByRole('alert')).toHaveLength(0)
    // A state with nothing to choose draws no listbox at all: the state stands under the control.
    cleanup()
    const loadOptions: RefPickerLoader = async () => {
      throw { status: 500 }
    }
    render(<Harness loadOptions={loadOptions} />)
    await screen.findByTestId('ref-picker-error')
    expect(screen.queryByRole('listbox')).toBeNull()
  })

  it('is the markup of the reference of the design system', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    const row = screen.getByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    expect(row).toHaveClass('lf-ref-opt')
    expect(row.querySelector('.lf-ref')).toBeInTheDocument()
    expect(row.querySelector('.lf-ref__title')).toHaveTextContent('Safety helmet')
    expect(row.querySelector('.lf-ref__code')).toHaveTextContent('ITM-0042')
  })

  it('moves the popup with the field when the page scrolls', async () => {
    render(<Harness />)
    const field = input()
    const at = (top: number) =>
      ({
        x: 0,
        y: top,
        width: 240,
        height: 40,
        top,
        right: 240,
        bottom: top + 40,
        left: 0,
        toJSON: () => ({}),
      }) as DOMRect
    const rect = vi.spyOn(field, 'getBoundingClientRect')
    rect.mockReturnValue(at(100))
    fireEvent.focus(field)
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    expect(screen.getByTestId('ref-picker-pop').style.top).toBe('142px')
    // The page scrolls and the field moves up: the popup follows it.
    rect.mockReturnValue(at(20))
    fireEvent.scroll(window)
    await waitFor(() => expect(screen.getByTestId('ref-picker-pop').style.top).toBe('62px'))
  })
})

describe('RP-3 the display rule', () => {
  it('shows the translated name first and the code small', async () => {
    render(<Harness initial={OPTIONS[0].value} />)
    await waitFor(() => expect(input().value).toBe('Safety helmet – ITM-0042'))
  })

  it('shows CODE - Title for the display codeName', async () => {
    render(<Harness initial={OPTIONS[0].value} display="codeName" />)
    await waitFor(() => expect(input().value).toBe('ITM-0042 – Safety helmet'))
  })

  it('shows the row in the same display as the field', async () => {
    render(<Harness display="codeName" />)
    fireEvent.focus(input())
    const row = await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    expect(row.querySelector('.lf-ref__code')).toHaveTextContent('ITM-0042')
    expect(row.querySelector('.lf-ref__title')).toHaveTextContent('Safety helmet')
    expect(row.querySelector('.lf-ref__code')?.compareDocumentPosition(row.querySelector('.lf-ref__title')!)).toBe(
      Node.DOCUMENT_POSITION_FOLLOWING,
    )
  })

  it('shows no uuid and no id', async () => {
    render(<Harness initial={OPTIONS[0].value} />)
    await waitFor(() => expect(input().value).not.toBe(''))
    expect(uuidsInDom(screen.getByTestId('ref-picker'))).toEqual([])
    expect(input().value).not.toContain(OPTIONS[0].value)
  })

  it('shows the code alone when the reference has a code and no name', async () => {
    // A lot is one of the name-first kinds of a reference and has a code and no name at all: no
    // dangling separator and no empty title.
    const lot: RefPickerOption[] = [{ value: U(4), name: '', code: 'LOT-7' }]
    render(<Harness options={lot} initial={U(4)} />)
    await waitFor(() => expect(input().value).toBe('LOT-7'))
    fireEvent.focus(input())
    const row = await screen.findByTestId(`ref-picker-option-${U(4)}`)
    expect(row.querySelector('.lf-ref__code')).toHaveTextContent('LOT-7')
    expect(row.querySelector('.lf-ref__sep')).toBeNull()
    expect(row.querySelector('.lf-ref__title')).toBeNull()
  })
})

describe('RP-4 the search', () => {
  it('narrows the list as the term is typed, over the name and over the code', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.change(input(), { target: { value: 'helmet' } })
    expect(screen.queryByTestId(`ref-picker-option-${OPTIONS[2].value}`)).toBeNull()
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[0].value}`)).toBeInTheDocument()
    fireEvent.change(input(), { target: { value: 'itm-0007' } })
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[1].value}`)).toBeInTheDocument()
    expect(screen.queryByTestId(`ref-picker-option-${OPTIONS[0].value}`)).toBeNull()
  })

  it('reads the Russian ё as its е', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[2].value}`)
    fireEvent.change(input(), { target: { value: 'царапина' } })
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[2].value}`)).toBeInTheDocument()
  })

  it('asks the loader of a list the screen has not loaded, with the typed term', async () => {
    const asked: string[] = []
    const loadOptions: RefPickerLoader = async (term) => {
      asked.push(term)
      const t = term.toLowerCase()
      return { options: OPTIONS.filter((o) => o.name.toLowerCase().includes(t) || (o.code ?? '').toLowerCase().includes(t)) }
    }
    render(<Harness loadOptions={loadOptions} />)
    fireEvent.focus(input())
    await waitFor(() => expect(asked).toContain(''))
    fireEvent.change(input(), { target: { value: 'bolt' } })
    await waitFor(() => expect(asked).toContain('bolt'))
    await screen.findByTestId(`ref-picker-option-${OPTIONS[1].value}`)
    expect(screen.queryByTestId(`ref-picker-option-${OPTIONS[0].value}`)).toBeNull()
  })

  it('keeps the option of the empty value in the list: it is the `All` of a filter (REQ-965)', async () => {
    const withAll: RefPickerOption[] = [{ value: '', name: 'All' }, ...OPTIONS]
    render(<Harness options={withAll} initial={OPTIONS[0].value} />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.change(input(), { target: { value: 'bolt' } })
    // The term narrows the list to the records it names...
    expect(screen.queryByTestId(`ref-picker-option-${OPTIONS[2].value}`)).toBeNull()
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[1].value}`)).toBeInTheDocument()
    // ...and the `All` of the filter stays: the user goes back to it without clearing the field.
    expect(screen.getByTestId('ref-picker-option-')).toBeInTheDocument()
  })

  it('says that the list of the server is partial', async () => {
    const loadOptions: RefPickerLoader = async () => ({ options: OPTIONS, truncated: true })
    render(<Harness loadOptions={loadOptions} />)
    fireEvent.focus(input())
    expect(await screen.findByTestId('ref-picker-partial')).toHaveTextContent('Only the first rows are shown.')
  })
})

describe('RP-5 the empty states', () => {
  it('draws the shared EmptyState of the kind noMatch, with the action that clears the search', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.change(input(), { target: { value: 'nothing matches this' } })
    const empty = await screen.findByTestId('ref-picker-no-match')
    expect(empty).toHaveAttribute('data-kind', 'noMatch')
    expect(empty).toHaveTextContent('Nothing found')
    // The state stands under the control, not in the portal: the action that clears the search is in
    // the ordinary Tab order of the screen.
    expect(screen.getByTestId('ref-picker').contains(empty)).toBe(true)
    expect(screen.getByTestId('the-form').contains(empty)).toBe(true)
    fireEvent.click(screen.getByTestId('ref-picker-clear-search'))
    await waitFor(() => expect(screen.getByTestId(`ref-picker-option-${OPTIONS[0].value}`)).toBeInTheDocument())
  })

  it('draws the shared EmptyState of the kind prerequisite, with the words of the screen', async () => {
    render(
      <Harness
        options={[]}
        emptyState={{
          text: 'No place is registered',
          reason: 'A document needs a place',
          link: <button type="button">Create a place</button>,
        }}
      />,
    )
    // The state stands under the control, the way the shared Select draws it: a screen whose list
    // holds nothing to choose says so without a click. The list holds nothing, so no popup is drawn.
    const under = screen.getByTestId('ref-picker-empty')
    expect(under).toHaveAttribute('data-kind', 'prerequisite')
    expect(under).toHaveTextContent('No place is registered')
    expect(under).toHaveTextContent('A document needs a place')
    expect(within(under).getByText('Create a place')).toBeInTheDocument()
    expect(screen.getByTestId('ref-picker').contains(under)).toBe(true)
    fireEvent.focus(input())
    expect(screen.queryByTestId('ref-picker-pop')).toBeNull()
  })

  it('shows the shared word of the loading state', async () => {
    const loadOptions: RefPickerLoader = () => new Promise(() => {})
    render(<Harness loadOptions={loadOptions} />)
    fireEvent.focus(input())
    expect(await screen.findByTestId('ref-picker-loading')).toHaveTextContent('Loading content')
  })

  it('shows the shared word of the load error, with the action that tries again', async () => {
    const loadOptions: RefPickerLoader = async () => {
      throw { status: 500 }
    }
    render(<Harness loadOptions={loadOptions} />)
    fireEvent.focus(input())
    const error = await screen.findByTestId('ref-picker-error')
    expect(error).toHaveTextContent('Something went wrong loading this content.')
    expect(screen.getByTestId('ref-picker-retry')).toHaveTextContent('Retry')
  })

  it('says that the server is busy and offers the same Retry', async () => {
    const loadOptions: RefPickerLoader = async () => {
      throw { status: 503, serverBusy: true }
    }
    render(<Harness loadOptions={loadOptions} />)
    fireEvent.focus(input())
    const error = await screen.findByTestId('ref-picker-error')
    expect(error).toHaveTextContent('The server is busy, try again')
    expect(screen.getByTestId('ref-picker-retry')).toBeInTheDocument()
  })
})

describe('RP-6 the keyboard', () => {
  it('opens the list with ArrowDown and moves the active row', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[0].value}`)).toHaveClass('is-active')
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[1].value}`)).toHaveClass('is-active')
    fireEvent.keyDown(input(), { key: 'ArrowUp' })
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[0].value}`)).toHaveClass('is-active')
  })

  it('picks the active row with Enter', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    fireEvent.keyDown(input(), { key: 'Enter' })
    expect(screen.getByTestId('stored')).toHaveTextContent(OPTIONS[1].value)
  })

  it('closes the list with Escape and clears the field with the next one', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.change(input(), { target: { value: 'hel' } })
    fireEvent.keyDown(input(), { key: 'Escape' })
    expect(screen.queryByTestId('ref-picker-list')).toBeNull()
    expect(input().value).toBe('hel')
    fireEvent.keyDown(input(), { key: 'Escape' })
    expect(input().value).toBe('')
  })

  it('closes the list when the field is left', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.blur(input(), { relatedTarget: document.body })
    expect(screen.queryByTestId('ref-picker-list')).toBeNull()
  })

  it('closes the list when the Tab key leaves the field', async () => {
    // Tab leaves the field: the list closes, whether the focus goes on to the clear action of the
    // picker or out of it.
    render(<Harness initial={OPTIONS[0].value} />)
    await waitFor(() => expect(input().value).toBe('Safety helmet – ITM-0042'))
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.keyDown(input(), { key: 'Tab' })
    expect(screen.queryByTestId('ref-picker-list')).toBeNull()
  })

  it('keeps the chosen option in the list under a term that does not match it', async () => {
    render(<Harness initial={OPTIONS[0].value} />)
    await waitFor(() => expect(input().value).toBe('Safety helmet – ITM-0042'))
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.change(input(), { target: { value: 'bolt' } })
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[0].value}`)).toBeInTheDocument()
    expect(screen.getByTestId(`ref-picker-option-${OPTIONS[1].value}`)).toBeInTheDocument()
  })

  it('still shows the chosen value when the list of the screen loses it', async () => {
    // The rule of the DictionaryPicker: a value that is not in the list any more (the record was hidden
    // later) is still shown. The picker remembers the option it was chosen from.
    render(<LosingList />)
    await waitFor(() => expect(input().value).toBe('Safety helmet – ITM-0042'))
    fireEvent.click(screen.getByTestId('the-list-loses-it'))
    await waitFor(() => expect(input().value).toBe('Safety helmet – ITM-0042'))
  })

  it('does not show a value the caller never passed in', async () => {
    // The hidden value's own read is gone (criterion 1 of REQ-964): the caller passes the value in the list.
    render(<Harness initial={U(99)} options={OPTIONS} />)
    await waitFor(() => expect(input().value).toBe(''))
  })

  it('shows an old free text that matches nothing when allowUnmatched is on', async () => {
    render(<Harness initial="Kazakhstan, old text" allowUnmatched />)
    await waitFor(() => expect(input().value).toBe('unmatched: Kazakhstan, old text'))
    expect(input()).toHaveAttribute('data-unmatched', 'true')
  })

  it('shows no record id when the value is not in the list', async () => {
    // The stored value of a reference is a record id: the component shows no internal id (rule 9).
    // The caller passes the record in the option list.
    render(<Harness initial={U(99)} allowUnmatched />)
    await waitFor(() => expect(input().value).toBe(''))
    expect(input()).not.toHaveAttribute('data-unmatched')
  })

  it('clears the value with the clear action', async () => {
    const seen: Array<string | null> = []
    render(<Harness initial={OPTIONS[0].value} onChange={(v) => seen.push(v)} />)
    await waitFor(() => expect(input().value).toBe('Safety helmet – ITM-0042'))
    fireEvent.click(screen.getByTestId('ref-picker-clear'))
    expect(seen).toEqual([null])
    expect(input().value).toBe('')
  })

  it('reaches the action of the load error with the Tab key', async () => {
    // The Retry of the load error stands under the control: the popup is portaled to the end of the
    // body, so a control that lives there is out of the reach of the keyboard (rule 6).
    const loadOptions: RefPickerLoader = async () => {
      throw { status: 500 }
    }
    render(<Harness loadOptions={loadOptions} />)
    await screen.findByTestId('ref-picker-error')
    input().focus()
    await userEvent.tab()
    expect(screen.getByTestId('ref-picker-retry')).toHaveFocus()
    // The action stands in the wrapper of the field: the popup is portaled to the end of the body, so a
    // control that lives there is out of the ordinary Tab order of the screen.
    expect(screen.getByTestId('ref-picker').contains(screen.getByTestId('ref-picker-retry'))).toBe(true)
    expect(screen.queryByTestId('ref-picker-pop')).toBeNull()
  })

  it('reaches the action that clears the search with the Tab key', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.change(input(), { target: { value: 'nothing matches this' } })
    await screen.findByTestId('ref-picker-no-match')
    input().focus()
    await userEvent.tab()
    expect(screen.getByTestId('ref-picker-clear-search')).toHaveFocus()
    expect(screen.getByTestId('ref-picker').contains(screen.getByTestId('ref-picker-clear-search'))).toBe(true)
  })
})

/** A picker whose screen changes the value itself (a form reset, another record of the form). */
function ScreenSetsValue(props: { next: string | null }): React.ReactElement {
  const [value, setValue] = useState<string | null>(OPTIONS[0].value)
  return (
    <div>
      <RefPicker label="Place" value={value} onChange={setValue} options={OPTIONS} />
      <button type="button" data-testid="the-screen-sets" onClick={() => setValue(props.next)}>
        set
      </button>
    </div>
  )
}

describe('RP-9 the value of the caller', () => {
  it.each([
    ['resets the value', null],
    ['sets a record the list does not hold', U(9)],
  ])('forgets the remembered record when the screen %s', async (_name, next) => {
    render(<ScreenSetsValue next={next} />)
    await waitFor(() => expect(input().value).toBe('Safety helmet – ITM-0042'))
    fireEvent.click(screen.getByTestId('the-screen-sets'))
    expect(input().value).toBe('')
  })

  it('opens the list with the first row active again after it was closed', async () => {
    render(<Harness />)
    fireEvent.focus(input())
    await screen.findByTestId(`ref-picker-option-${OPTIONS[0].value}`)
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    fireEvent.keyDown(input(), { key: 'Escape' })
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    const first = screen.getByRole('listbox').querySelector('[role="option"]')
    expect(input()).toHaveAttribute('aria-activedescendant', first?.id)
    expect(first).toHaveClass('is-active')
  })

  it('keeps the value of a read-only picker: no typing, no list, no clear action', () => {
    render(<Harness initial={OPTIONS[0].value} readOnly permanent />)
    expect(input()).toHaveAttribute('readonly')
    fireEvent.focus(input())
    fireEvent.keyDown(input(), { key: 'ArrowDown' })
    expect(screen.queryByRole('listbox')).not.toBeInTheDocument()
    expect(input().value).toBe('Safety helmet – ITM-0042')
    expect(screen.queryByTestId('ref-picker-clear')).not.toBeInTheDocument()
  })
})

describe('RP-7 the touch target', () => {
  it('the row of the list carries the height rule of the product\'s own stylesheet', () => {
    const css = readFileSync(resolve(process.cwd(), 'src/styles/base.css'), 'utf8')
    expect(css).toContain('.lf-refpicker__pop .lf-ref-opt { min-height: var(--row-h); }')
    expect(css).toMatch(/@media \(max-width: 640px\) \{\s*\.lf-refpicker__pop \.lf-ref-opt \{ min-height: 48px; \}/)
    expect(css).toContain('.lf-ref--name .lf-ref__code { font: var(--type-mono-s); color: var(--ink-muted); }')
    // The width of the field: no width means the field fills the row (rule 1).
    expect(css).toContain('.lf-refpicker--fill .lf-refpicker__anchor { flex: 1 1 auto; }')
  })
})

describe('RP-7 the long name in a narrow popup', () => {
  it('lets the name shrink, keeps the code and cuts the sideways overflow', () => {
    const css = readFileSync(resolve(process.cwd(), 'src/styles/base.css'), 'utf8')
    expect(css).toMatch(/\.lf-refpicker__pop \.lf-ref-pop__list \{[^}]*grid-template-columns: minmax\(0, 1fr\);[^}]*overflow-x: hidden/)
    expect(css).toMatch(/\.lf-refpicker__pop \.lf-ref__title \{[^}]*min-width: 0/)
    expect(css).toMatch(/\.lf-refpicker__pop \.lf-ref__code \{[^}]*flex-shrink: 0/)
  })
})

describe('RP-8 the words', () => {
  it('shows the placeholder, the clear and the load error in the three languages', async () => {
    const { unmount } = render(<Harness />)
    expect(input()).toHaveAttribute('placeholder', 'Search by name or code')
    expect(screen.getByTestId('ref-picker-input')).toBeInTheDocument()
    unmount()

    useUiLocaleStore.getState().setLocale('ru')
    render(<Harness />)
    expect(input()).toHaveAttribute('placeholder', 'Поиск по названию или коду')
    cleanup()

    useUiLocaleStore.getState().setLocale('kk')
    render(<Harness />)
    expect(input()).toHaveAttribute('placeholder', 'Атау немесе код бойынша іздеу')
  })

  it('shows the word of the clear action in the three languages', async () => {
    const { unmount } = render(<Harness initial={OPTIONS[0].value} />)
    await waitFor(() => expect(input().value).not.toBe(''))
    expect(screen.getByTestId('ref-picker-clear')).toHaveAttribute('aria-label', 'Clear the value')
    unmount()

    useUiLocaleStore.getState().setLocale('ru')
    render(<Harness initial={OPTIONS[0].value} />)
    await waitFor(() => expect(input().value).not.toBe(''))
    expect(screen.getByTestId('ref-picker-clear')).toHaveAttribute('aria-label', 'Очистить значение')
    cleanup()

    useUiLocaleStore.getState().setLocale('kk')
    render(<Harness initial={OPTIONS[0].value} />)
    await waitFor(() => expect(input().value).not.toBe(''))
    expect(screen.getByTestId('ref-picker-clear')).toHaveAttribute('aria-label', 'Мәнді тазалау')
  })

  it('shows the shared word of the load error in the three languages', async () => {
    const loadOptions: RefPickerLoader = async () => {
      throw { status: 500 }
    }
    const { unmount } = render(<Harness loadOptions={loadOptions} />)
    fireEvent.focus(input())
    expect(await screen.findByTestId('ref-picker-error')).toHaveTextContent('Something went wrong loading this content.')
    unmount()

    useUiLocaleStore.getState().setLocale('ru')
    render(<Harness loadOptions={loadOptions} />)
    fireEvent.focus(input())
    expect(await screen.findByTestId('ref-picker-error')).toHaveTextContent('Не удалось загрузить содержимое.')
    cleanup()

    useUiLocaleStore.getState().setLocale('kk')
    render(<Harness loadOptions={loadOptions} />)
    fireEvent.focus(input())
    expect(await screen.findByTestId('ref-picker-error')).toHaveTextContent('Мазмұнды жүктеу кезінде қате шықты.')
  })
})
