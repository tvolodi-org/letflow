// @vitest-environment node
/**
 * filterBarSearch - T-5537 (platform rule 29c, T-5428): the filter bar of a list keeps visible on a phone
 * only what the page gives it as its `search`. A page that puts its search field among the children of the
 * bar hides it behind the button "Filters", so a person has to open the filters to search.
 *
 * The check reads the tree: every `<FilterBar>` of a `.tsx` file of web/src is looked at, and a search
 * input among its children is a failure. The pages that are still written down are listed below with the
 * task that carries them; the list only goes down (the codes page, T-5413).
 *
 * Not scanned: the tests and the dev harness. The `search` of the bar is an attribute of the element, not
 * a child, so it is never counted.
 */
import { describe, it, expect } from 'vitest'
import { readFileSync, readdirSync } from 'node:fs'
import path from 'node:path'
import ts from 'typescript'

const SRC_ROOT = path.resolve(__dirname, '..')

/** The pages whose search still stands among the children of the bar, and the task that moves it. */
const KNOWN: Record<string, string> = {
  'modules/codes/CodesPage.tsx': 'T-5413 moves the search of the codes page to the `search` of the bar',
}

/** The attributes that say what an input is; a value that mentions the search makes it a search field.
 *  `label` and `hint` belong to the `Field` around it: a field labelled "Search" holds a search field. */
const SEARCH_ATTRS = ['type', 'name', 'data-testid', 'placeholder', 'aria-label', 'id', 'label', 'hint']
const SEARCH_WORD = /search/i

type Attrs = Record<string, string>

function attributesOf(open: ts.JsxOpeningElement | ts.JsxSelfClosingElement, file: ts.SourceFile): Attrs {
  const out: Attrs = {}
  for (const prop of open.attributes.properties) {
    if (!ts.isJsxAttribute(prop)) continue
    const name = prop.name.getText(file)
    if (!SEARCH_ATTRS.includes(name)) continue
    const value = prop.initializer?.getText(file) ?? ''
    out[name] = value
  }
  return out
}

const isSearch = (attrs: Attrs): boolean => SEARCH_ATTRS.some((name) => SEARCH_WORD.test(attrs[name] ?? ''))

/** The number of search inputs that stand among the children of a `FilterBar` of the source. */
export function countSearchAmongChildren(source: string): number {
  const file = ts.createSourceFile('file.tsx', source, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
  let count = 0

  /** The children of the bar: a `Field` (a labelled field) counts as the label of the input inside it. */
  const walk = (node: ts.Node, labels: Attrs[]): number => {
    if (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node)) {
      const open = ts.isJsxElement(node) ? node.openingElement : node
      const name = ts.isIdentifier(open.tagName) ? open.tagName.text : ''
      const attrs = attributesOf(open, file)
      if (name === 'input') return isSearch(attrs) || labels.some(isSearch) ? 1 : 0
      const next = name === 'Field' ? [...labels, attrs] : labels
      let total = 0
      if (ts.isJsxElement(node)) for (const child of node.children) total += walk(child, next)
      return total
    }
    let total = 0
    ts.forEachChild(node, (child) => {
      total += walk(child, labels)
    })
    return total
  }

  const visit = (node: ts.Node): void => {
    if (ts.isJsxElement(node)) {
      const open = node.openingElement
      if (ts.isIdentifier(open.tagName) && open.tagName.text === 'FilterBar') {
        for (const child of node.children) count += walk(child, [])
        return
      }
    }
    ts.forEachChild(node, visit)
  }
  visit(file)
  return count
}

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) return entry.name === '__tests__' || entry.name === 'dev' ? [] : sourceFiles(full)
    return entry.name.endsWith('.tsx') && !/\.(test|spec)\.tsx$/.test(entry.name) ? [full] : []
  })
}

/** One line for every page that differs from the list: what to do about it. */
export function differences(found: Record<string, number>, known: Record<string, string>): string[] {
  const names = [...new Set([...Object.keys(found), ...Object.keys(known)])].sort()
  return names.flatMap((name) => {
    const now = found[name] ?? 0
    if (now > 0 && !known[name]) {
      return [
        `${name}: the search stands among the children of the FilterBar, so on a phone it is behind the button "Filters". Give it as the \`search\` of the bar.`,
      ]
    }
    if (now > 0 && known[name]) return []
    if (now === 0 && known[name]) {
      return [`${name}: the list says the search still stands among the children, but it does not. Remove the row.`]
    }
    return []
  })
}

function scanTree(): Record<string, number> {
  const found: Record<string, number> = {}
  for (const file of sourceFiles(SRC_ROOT)) {
    const n = countSearchAmongChildren(readFileSync(file, 'utf-8'))
    if (n > 0) found[path.relative(SRC_ROOT, file).split(path.sep).join('/')] = n
  }
  return found
}

describe('T-5537 the search of a list stands on the page of a phone', () => {
  it('every page of web/src gives its search as the `search` of the bar', () => {
    expect(sourceFiles(SRC_ROOT).length).toBeGreaterThan(100)
    expect(differences(scanTree(), KNOWN)).toEqual([])
  }, 60_000)

  it('the five pages of the task give their search to the bar', () => {
    const pages = [
      'modules/assets/AssetCardsPage.tsx',
      'modules/catalog_items/items/ItemsPage.tsx',
      'pages/admin/tenants/TenantsPage.tsx',
      'pages/definitions/DefinitionListPage.tsx',
      'pages/dlq/DlqPage.tsx',
    ]
    for (const name of pages) {
      const source = readFileSync(path.join(SRC_ROOT, name), 'utf-8')
      expect(countSearchAmongChildren(source), name).toBe(0)
      expect(source, name).toMatch(/<FilterBar[\s\S]*?search=/)
    }
  })
})

describe('the check itself', () => {
  it('counts a search among the children of the bar and not the `search` of the bar', () => {
    expect(countSearchAmongChildren('<FilterBar><input data-testid="a-search" /></FilterBar>')).toBe(1)
    expect(countSearchAmongChildren('<FilterBar><input type="search" /></FilterBar>')).toBe(1)
    expect(countSearchAmongChildren('<FilterBar><Field label="Search"><input type="text" /></Field></FilterBar>')).toBe(1)
    expect(countSearchAmongChildren('<FilterBar search={<input data-testid="a-search" />}><select /></FilterBar>')).toBe(0)
  })

  it('does not count a field that is not a search', () => {
    expect(countSearchAmongChildren('<FilterBar><Field label="Kind"><input type="text" /></Field></FilterBar>')).toBe(0)
    expect(countSearchAmongChildren('<FilterBar><select /><select /></FilterBar>')).toBe(0)
    expect(countSearchAmongChildren('<FilterBar><input type="text" /></FilterBar>')).toBe(0)
  })

  it('fails a new page, and a page of the list that does not need it any more', () => {
    expect(differences({ 'a.tsx': 1 }, {})).toHaveLength(1)
    expect(differences({ 'a.tsx': 1 }, { 'a.tsx': 'T-5413' })).toEqual([])
    expect(differences({}, { 'a.tsx': 'T-5413' })).toHaveLength(1)
    expect(differences({}, {})).toEqual([])
  })
})

/** The page of the business processes gives a raw input (no Field). A width of 280px made the bar wider
 *  than a phone and the button "Filters" was cut off, so the input shrinks there. */
describe('a raw search input of a bar on a phone', () => {
  const css = readFileSync(path.join(SRC_ROOT, 'styles/base.css'), 'utf8')

  it('takes the width of its place and may shrink', () => {
    expect(css).toMatch(/\.lf-toolbar--phone \.lf-toolbar__search > input \{ width: 100%; min-width: 0; \}/)
  })

  it('keeps 280px on the desktop', () => {
    expect(css).toMatch(/\.lf-toolbar--search-bare \.lf-toolbar__search > input \{ width: 280px; \}/)
  })
})
