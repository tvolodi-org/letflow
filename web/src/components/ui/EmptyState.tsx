/** EmptyState — text and (optional) action for a list with nothing in it
 *  (NOTES.md §2). Works alone or inside a table wrapper (`.lf-table-wrap
 *  .lf-empty` squares the corners in CSS).
 *
 *  The four kinds of design rule 25 (letflow-design/platform/NOTES.md):
 *    none            — no records yet; the create action of the caller,
 *    noMatch         — the search or the filter matches nothing; the action that clears it,
 *    nothingSelected — an empty master-detail pane; no action,
 *    prerequisite    — a record the screen depends on is missing; the link that creates it.
 *  A kind carries the default title and the default text of the shared words
 *  (uiMessages.ts); the props title, text and action override them.
 *
 *  A call site that names NO kind draws exactly as it drew before the kinds: the words
 *  of a kind are the defaults of the call sites that ask for a kind by name, so no
 *  existing call site gains a title or a text it did not have.
 */

import React from 'react'
import { Inbox } from 'lucide-react'
import { useUiMessages, type UiMessageId } from './uiMessages'

export type EmptyStateKind = 'none' | 'noMatch' | 'nothingSelected' | 'prerequisite'

/** The shared words of every kind: the title, and the text where the kind has one
 *  (the reason of a prerequisite is the caller's, so that kind has no text of its own). */
const KIND_WORDS: Record<EmptyStateKind, { title: UiMessageId; text?: UiMessageId }> = {
  none: { title: 'emptyNoneTitle', text: 'emptyNoneText' },
  noMatch: { title: 'emptyNoMatchTitle', text: 'emptyNoMatchText' },
  nothingSelected: { title: 'emptyNothingSelectedTitle', text: 'emptyNothingSelectedText' },
  prerequisite: { title: 'emptyPrerequisiteTitle' },
}

export interface EmptyStateProps {
  /** The kind of the empty state (design rule 25). Its default title and text are used
   *  where the caller gives none of its own; a call site that names no kind at all keeps
   *  the words it had. */
  kind?: EmptyStateKind
  /** Icon element; default is a neutral inbox. Give it `className="lf-icon lf-empty__icon"`. */
  icon?: React.ReactNode
  /** Overrides the title of the kind. */
  title?: string
  /** Overrides the text of the kind. */
  text?: React.ReactNode
  /** Usually a Button. The rule of the action per kind: the create action (none), the
   *  action that clears the search (noMatch), no action (nothingSelected), the link to the
   *  screen that creates the missing record (prerequisite). */
  action?: React.ReactNode
  'data-testid'?: string
}

export function EmptyState(props: EmptyStateProps): React.ReactElement {
  const { icon, kind, title, text, action } = props
  const msgs = useUiMessages()
  const words = KIND_WORDS[kind ?? 'none']
  // The words of a kind are the defaults of the call sites that name a kind; a call site
  // that names none keeps the shape it had (its own title, no text unless it passes one).
  const named = kind !== undefined
  const shownTitle = title ?? (named ? msgs[words.title] : undefined)
  const shownText = text ?? (named && words.text ? msgs[words.text] : undefined)
  return (
    <div
      className="lf-empty"
      data-testid={props['data-testid'] ?? 'empty-state'}
      data-kind={kind ?? 'none'}
    >
      {icon ?? <Inbox className="lf-icon lf-empty__icon" aria-hidden="true" />}
      <p className="lf-empty__title">{shownTitle}</p>
      {shownText !== undefined && shownText !== null && <p className="lf-empty__text">{shownText}</p>}
      {action}
    </div>
  )
}
