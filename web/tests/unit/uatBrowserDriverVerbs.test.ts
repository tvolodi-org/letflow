// @vitest-environment jsdom
/** T-4448: two lookups of the browser driver, played through `playScenario` on a fake page. `expect_text` takes the
 *  first VISIBLE match (a hidden `<option>` of a state filter carries the same word as the state of the order and
 *  stands first in the document), and `click` reaches an entry of a menu (role `menuitem`). */
import { createElement } from 'react'
import { cleanup, render, screen } from '@testing-library/react'
import { afterEach, describe, expect, it, vi } from 'vitest'

vi.mock('@playwright/test', async (importOriginal) => ({
  ...(await importOriginal<Record<string, unknown>>()),
  expect: (loc: { isVisible: () => boolean }) => ({
    toBeVisible: async () => {
      if (!loc.isVisible()) throw new Error('not visible')
    },
  }),
}))

import { ActorRegistry } from '../e2e/uat-browser/actors'
import { labelRe, playScenario, type Session } from '../e2e/uat-browser/driver'
import type { Scenario } from '../e2e/uat-browser/format'
import { DateField } from '../../src/components/ui/DateField'
import { useUiLocaleStore } from '../../src/i18n/uiLocaleStore'

interface El {
  role: string
  text: string
  visible: boolean
}

function fakePage(dom: El[], clicked: string[]) {
  const locator = (els: El[]): Record<string, unknown> => ({
    els,
    or: (other: { els: El[] }) => locator([...els, ...other.els]),
    filter: (o: { visible?: boolean }) => locator(o.visible ? els.filter((e) => e.visible) : els),
    first: () => locator(els.slice(0, 1)),
    isVisible: () => els.length > 0 && els[0].visible,
    waitFor: async () => {
      if (!els[0]?.visible) throw new Error('not visible')
    },
    click: async () => {
      if (!els[0]?.visible) throw new Error('not clickable')
      clicked.push(`${els[0].role}:${els[0].text}`)
    },
    count: async () => 0,
    innerText: async () => '',
  })
  return {
    getByText: (text: string) => locator(dom.filter((e) => e.text.includes(text))),
    getByRole: (role: string, o: { name: RegExp }) => locator(dom.filter((e) => e.role === role && o.name.test(e.text))),
    locator: () => locator([]),
    screenshot: async () => undefined,
    url: () => 'https://qa.example/',
  }
}

async function play(ui: unknown[], dom: El[], clicked: string[] = []): Promise<void> {
  const s = {
    id: 'T-4448-verbs', bp_entry: 'BP-PLATFORM-61', mode: 'browser', language: 'ru', viewport: '1440x900', inputs: [],
    steps: [{ id: 'S1', actor: 'admin', ui }], cleanup: [],
  } as unknown as Scenario
  const actors = new ActorRegistry<Session>(
    {},
    async () => ({ session: { page: fakePage(dom, clicked) as never, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
  )
  await playScenario(s, actors, {}, { outDir: '/tmp/uat-browser-driver-verbs', base: 'https://qa.example', request: {} as never })
}

describe('the label of a field', () => {
  it('matches a required field as the shared Field writes it: the star and the word of the speech reader', () => {
    for (const text of ['Department', 'Department *', 'Department * required', 'Department *required']) {
      expect(labelRe('Department').test(text), text).toBe(true)
    }
    expect(labelRe('Подразделение').test('Подразделение * обязательно')).toBe(true)
    expect(labelRe('Бөлімше').test('Бөлімше * міндетті')).toBe(true)
    expect(labelRe('Department').test('Department required')).toBe(false)
    expect(labelRe('Подразделение').test('Структурное подразделение')).toBe(false)
  })
})

describe('the label of an optional field', () => {
  afterEach(() => {
    cleanup()
    useUiLocaleStore.getState().setLocaleTransient(null)
  })

  // T-5592: the shared field writes the optional mark inside the label, so it is part of the accessible
  // name of the control ("По дату необязательно"); the scenario names the field "По дату" (BP-HR-34, U5).
  it.each([
    ['ru', 'По дату'],
    ['kk', 'Күніне дейін'],
    ['en', 'To date'],
  ] as const)('finds the real optional date field by its name alone (%s)', (lang, label) => {
    useUiLocaleStore.getState().setLocaleTransient(lang)
    render(createElement(DateField, { label, value: '', onChange: () => undefined, optional: true }))
    const input = screen.getByRole('combobox', { name: labelRe(label) })
    expect(input).toBe(screen.getByLabelText(labelRe(label)))
  })
})

describe('the lookups of the browser driver', () => {
  const option: El = { role: 'option', text: 'Напечатан', visible: false }

  it('expect_text takes the visible match when a hidden option stands before it', async () => {
    await expect(play([{ expect_text: 'Напечатан' }], [option, { role: 'status', text: 'Напечатан', visible: true }])).resolves.toBeUndefined()
  })

  it('expect_text fails when only the hidden option holds the text', async () => {
    await expect(play([{ expect_text: 'Напечатан' }], [option])).rejects.toThrow(/Напечатан/)
  })

  it('click reaches the entry of a menu', async () => {
    const clicked: string[] = []
    await play([{ click: 'Сверхурочная работа' }], [{ role: 'menuitem', text: 'Сверхурочная работа', visible: true }], clicked)
    expect(clicked).toEqual(['menuitem:Сверхурочная работа'])
  })
})
