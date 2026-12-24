/** T-1442 — icons of the side nav entries. The collapsed nav shows icons only, so every entry needs one:
 *  a lucide icon for the fixed routes, the first letter of the label (an svg glyph) for module entries with no mapping.
 *  Both are decorative (`aria-hidden`); the label text stays in the DOM and in `title`.
 *  T-5104 (F3): a nested entry (one under a group of the menu) with no icon of its own gets NO glyph — the letter of
 *  a nested entry repeats itself in every group of module entries, and a letter reads as a name the reader cannot place. */
import {
  Activity, BarChart3, Boxes, ClipboardList, FileCheck, FileUp, GitBranch, Globe, HeartPulse, Inbox,
  KeyRound, Layers, ListTodo, Package, Puzzle, ScrollText, Server, ShieldCheck, Users, UsersRound, Webhook, Workflow,
  Building2, Mail, CirclePlay, History, Hourglass, MessageSquareWarning, PackageCheck, type LucideIcon,
} from 'lucide-react'

const ICONS: Record<string, LucideIcon> = {
  '/instances': Workflow,
  '/tasks': ListTodo,
  '/definitions': GitBranch,
  '/reports': BarChart3,
  '/promotions': FileCheck,
  '/dlq': Inbox,
  '/webhooks': Webhook,
  '/admin/users': Users,
  '/admin/groups': UsersRound,
  '/admin/tokens': KeyRound,
  '/admin/audit': ScrollText,
  '/admin/process-metrics': BarChart3,
  '/admin/print-templates': ClipboardList,
  '/admin/notification-templates': Mail,
  '/admin/import': FileUp,
  '/admin/module-lifecycle': Layers,
  '/admin/health': HeartPulse,
  '/admin/metrics': BarChart3,
  '/admin/onboarding/new': Building2,
  '/admin/tenants': Globe,
  '/admin/services': Server,
  '/admin/module-rollouts': PackageCheck,
  '/admin/problem-reports': MessageSquareWarning,
  '/admin/platform-migrations': Activity,
  '/solution-packs': Puzzle,
  '/admin/event-retention': Hourglass,
  '/admin/codes': ShieldCheck,
  '/stock': Boxes,
  '/stock/journal': History,
  '/assets': Package,
}

/** The icon of a route, or undefined when the route has none of its own. */
function iconOf(to: string): LucideIcon | undefined {
  // T-3298: the entries of the startable processes (`/start/<name>`) share one icon.
  return to.startsWith('/start/') ? CirclePlay : ICONS[to]
}

/** True when the route brings an icon of its own (a nested entry keeps it; one without gets no glyph). */
export function hasNavIcon(to: string): boolean {
  return iconOf(to) !== undefined
}

/** Nav icon for a route; an entry with no mapping gets the first letter of its label as a glyph.
 *  A nested entry (one under a group of the menu) with no icon of its own gets no glyph at all: two groups of
 *  module entries share their first letters, and a letter reads as a name the reader cannot place. */
export function NavIcon({ to, label, nested = false }: { to: string; label: string; nested?: boolean }) {
  const Icon = iconOf(to)
  if (Icon) return <Icon className="lf-icon lf-icon--18" aria-hidden="true" />
  if (nested) return null
  const letter = (label.trim().charAt(0) || '•').toUpperCase()
  return (
    <svg className="lf-icon lf-icon--18" viewBox="0 0 24 24" aria-hidden="true" data-testid="nav-glyph">
      <text x="12" y="17" textAnchor="middle" fontSize="15" fontWeight="600" fill="currentColor">
        {letter}
      </text>
    </svg>
  )
}
