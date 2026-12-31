// @vitest-environment jsdom
/** T-5512: a module's menu entries sit in groups that are closed on the home page (docs/bp/platform-side-menu.md,
 *  R1.6), so a browser scenario that expects such an entry after `open: /` must open the groups first. The steps of the
 *  scenario files are replayed on the real NavTree, with the menu records the module files declare. */
import { readFileSync } from 'node:fs'
import { resolve } from 'node:path'
import { afterEach, describe, expect, it } from 'vitest'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import { NavTree } from '@/components/layout/NavTree'

const ROOT = resolve(__dirname, '..', '..', '..')
const read = (path: string) => readFileSync(resolve(ROOT, path), 'utf8')

/** The `menu:` records of a module file: the groups (no route) and the entries. */
function menuOf(module: string) {
  const source = read(`lib/letflow/modules/${module}/${module}.ex`)
  const records = [...source.matchAll(/%\{[^{}]*?key: "([\w.]+)",[^{}]*?label: %\{\s*"en" => "([^"]+)"/g)].map((m) => ({
    key: m[1],
    label: m[2],
    parent: /parent: "([\w.]+)"/.exec(m[0])?.[1],
    order: Number(/order: (\d+)/.exec(m[0])?.[1]),
    route: /route: "([^"]+)"/.exec(m[0])?.[1],
  }))
  return {
    groups: records.filter((r) => !r.route).map((r) => ({ key: r.key, parent: r.parent, order: r.order, label: r.label })),
    items: records.filter((r) => r.route).map((r) => ({ to: r.route!, label: r.label, parent: r.parent, order: r.order })),
  }
}

type Verb = { click?: { id?: string } | string; expect_visible?: string }

afterEach(cleanup)

describe('browser scenarios open the menu groups before they expect an entry of a module', () => {
  it.each([
    ['BP-HR-02-role-grant-ui', 'U4', 'hr', ['Employees (HR)', 'Orders']],
    ['BP-TENANT-ADMIN-49-custom-role-hr-clerk-ui', 'U20', 'hr', ['Employees (HR)', 'Orders']],
    ['BP-TENANT-ADMIN-19-first-admin-installs-module', 'U12', 'assets', ['Asset documents', 'Asset balances']],
  ])('%s, step %s', (file, stepId, module, entries) => {
    const scenario = JSON.parse(read(`test/uat/browser/${file}.json`)) as { steps: { id: string; ui?: Verb[] }[] }
    const ui = scenario.steps.find((s) => s.id === stepId)!.ui!
    const { groups, items } = menuOf(module)
    render(<NavTree items={items as never} groups={groups} pathname="/" flat={false} renderItem={(item) => <a key={item.to}>{item.label}</a>} />)

    const seen: string[] = []
    for (const verb of ui) {
      if (typeof verb.click === 'object' && verb.click.id?.startsWith('nav-branch-')) fireEvent.click(screen.getByTestId(verb.click.id))
      const label = verb.expect_visible
      if (label && entries.includes(label)) {
        expect(screen.queryByText(label), label).not.toBeNull()
        seen.push(label)
      }
    }
    expect(seen).toEqual(entries)
  })
})
