/** The levels of one section of the side menu (T-4631, slice 2 of docs/bp/platform-side-menu.md, requirement R1).
 *  The levels come from the menu records (`parent`, `order`); no module is known here. An item without a known
 *  parent is drawn flat, in its place; a group is drawn where its first visible item stands. */
import { useId, useState, type ReactNode } from 'react'
import { ChevronDown } from 'lucide-react'
import type { NavItem } from './navVisibility'
import { narrowNavTree } from './navSearch'

/** A group record of the menu, with its words in the language of the person. */
export interface NavGroupRecord {
  key: string
  parent?: string
  order: number
  label: string
}

export type NavTreeNode =
  | { kind: 'item'; order: number; item: NavItem }
  | { kind: 'group'; order: number; group: NavGroupRecord; children: NavTreeNode[] }

type TreeNode = NavTreeNode

/** `items` are the items this person sees, in today's order. */
export function buildNavTree(items: NavItem[], groups: NavGroupRecord[]): TreeNode[] {
  const byKey = new Map(groups.map((g) => [g.key, g]))
  const nodes = new Map<string, TreeNode & { kind: 'group' }>()
  const roots: TreeNode[] = []

  const groupNode = (group: NavGroupRecord, below: Set<string>): TreeNode & { kind: 'group' } => {
    const known = nodes.get(group.key)
    if (known) return known
    const node: TreeNode & { kind: 'group' } = { kind: 'group', order: group.order, group, children: [] }
    nodes.set(group.key, node)
    const parent = group.parent == null || below.has(group.parent) ? undefined : byKey.get(group.parent)
    if (parent) groupNode(parent, new Set([...below, group.key])).children.push(node)
    else roots.push(node)
    return node
  }

  for (const item of items) {
    const node: TreeNode = { kind: 'item', order: item.order ?? 0, item }
    const parent = item.parent == null ? undefined : byKey.get(item.parent)
    if (parent) groupNode(parent, new Set()).children.push(node)
    else roots.push(node)
  }
  return roots.map(settle)
}

function itemsUnder(node: TreeNode): NavItem[] {
  return node.kind === 'item' ? [node.item] : node.children.flatMap(itemsUnder)
}

/** Neighbours in the order of their records; a group with exactly one visible item becomes that item (R1.7). */
function settle(node: TreeNode): TreeNode {
  if (node.kind === 'item') return node
  const items = itemsUnder(node)
  if (items.length === 1) return { kind: 'item', order: node.order, item: items[0] }
  return { ...node, children: node.children.map(settle).sort((a, b) => a.order - b.order) }
}

const isCurrent = (to: string, pathname: string) => pathname === to || pathname.startsWith(`${to}/`)

/** The keys of the groups on the way to the page shown. */
function groupsOnTheWay(nodes: TreeNode[], pathname: string): string[] {
  return nodes.flatMap((node) =>
    node.kind === 'group' && itemsUnder(node).some((i) => isCurrent(i.to, pathname))
      ? [node.group.key, ...groupsOnTheWay(node.children, pathname)]
      : [],
  )
}

export function NavTree({
  items,
  groups,
  pathname,
  flat,
  search = '',
  labelOf = (item) => item.localizedLabel ?? item.label,
  renderItem,
}: {
  items: NavItem[]
  groups: NavGroupRecord[]
  pathname: string
  /** The icon rail: no groups, the items as they are (R1.9). */
  flat: boolean
  /** The text of the menu's search field (T-4632, R2): while it is not blank, only the matches and their parents are
   *  drawn, open. What the person opened or closed before typing is untouched. */
  search?: string
  /** The text a link shows, which is what the search matches. */
  labelOf?: (item: NavItem) => string
  /** Draws one item. The second argument is the depth of the item in the menu: 0 at the top of a section,
   *  1 and more under a group (T-5104, F3: a nested entry carries no letter glyph). */
  renderItem: (item: NavItem, depth: number) => ReactNode
}) {
  const idBase = useId()
  // What the person opened or closed by hand. Kept while the shell is mounted, never saved (R1.6).
  const [byHand, setByHand] = useState<Record<string, boolean>>({})
  const [seenPath, setSeenPath] = useState(pathname)
  // Groups closed by hand among the results of the text now in the field.
  const [inResults, setInResults] = useState<{ text: string; closed: string[] }>({ text: '', closed: [] })
  const searching = !flat && search.trim() !== ''
  const closedInResults = inResults.text === search ? inResults.closed : []
  const tree = buildNavTree(items, groups)
  const onTheWay = groupsOnTheWay(tree, pathname)
  if (seenPath !== pathname) {
    // A page opens: the groups on the way to it open, also those closed by hand before.
    setSeenPath(pathname)
    setByHand(Object.fromEntries(Object.entries(byHand).filter(([key, open]) => open || !onTheWay.includes(key))))
  }

  if (flat) return <>{items.map((item) => renderItem(item, 0))}</>

  const draw = (node: TreeNode, depth: number): ReactNode => {
    if (node.kind === 'item') return renderItem(node.item, depth)
    const { key, label } = node.group
    const open = searching ? !closedInResults.includes(key) : (byHand[key] ?? onTheWay.includes(key))
    const toggle = () =>
      searching
        ? setInResults({ text: search, closed: open ? [...closedInResults, key] : closedInResults.filter((k) => k !== key) })
        : setByHand({ ...byHand, [key]: !open })
    const id = `${idBase}-${key}`
    return (
      <div key={key} className="lf-sidenav__node">
        <button
          type="button"
          className="lf-sidenav__branch"
          aria-expanded={open}
          aria-controls={id}
          data-testid={`nav-branch-${key}`}
          onClick={toggle}
        >
          <ChevronDown className="lf-icon" aria-hidden="true" />
          <span>{label}</span>
        </button>
        <div id={id} className="lf-sidenav__children" hidden={!open}>
          {open && node.children.map((child) => draw(child, depth + 1))}
        </div>
      </div>
    )
  }

  return <>{(searching ? narrowNavTree(tree, search, labelOf) : tree).map((node) => draw(node, 0))}</>
}
