/** OrgScreen — GH 3609 / REQ-669, style S1, migrated to ListDetail by T-1890 (slice 4). The frame of the three
 *  org-structure screens (legal companies, sites, departments): PageHeader, then ListDetail kind=tree with the list
 *  or tree on the left and the record in the detail panel on the right (skill rule 2a: viewing and editing one
 *  record is never a modal). Owns the page states: loading skeleton, load error with retry, empty with an action.
 *  The panel has a close button and closes on Escape. Everything is built from the shared components; this file
 *  has no colour or spacing of its own.
 *
 *  REQ-959 (design rule 25): the empty list is the shared EmptyState with a kind, drawn in the LIST pane
 *  (see OrgEmptyList), and the empty right pane ("Nothing selected") is drawn only when the list holds a
 *  record: a list that is empty reads one state, not two. */
import type { ReactNode, RefObject } from 'react'
import { Plus, X } from 'lucide-react'
import type { UseQueryResult } from '@tanstack/react-query'
import { useIntl } from 'react-intl'
import { isServerBusy } from '@/api/busyRetry'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Checkbox } from '@/components/ui/Checkbox'
import { DetailHeader } from '@/components/ui/DetailHeader'
import { EmptyState } from '@/components/ui/EmptyState'
import { FetchError } from '@/components/ui/FetchError'
import { Field } from '@/components/ui/Field'
import { FormErrorSummary } from '@/components/ui/FormErrorSummary'
import { FormActions } from '@/components/ui/FormSection'
import { fieldErrorText, type FormRequired } from '@/components/ui/formRequired'
import { useFormMessages, useSummaryTitle } from '@/components/ui/formMessages'
import { ListDetail } from '@/components/ui/listDetail'
import { PageHeader } from '@/components/ui/PageHeader'
import { Skeleton } from '@/components/ui/Skeleton'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS, anyTruncated } from '@/lib/entities/fetchAllRecords'
import { StatusPill } from '@/components/ui/StatusPill'
import { TreeView, type TreeNode } from '@/components/ui/TreeView'
import { useOrgLocale } from './OrgIntlProvider'

export interface OrgScreenProps {
  title: string
  lede: string
  createLabel: string
  /** Layout screen id — remembered per user (ui.layout). */
  screen: string
  /** False hides every write action (create here; edit, move, retire in the panel). */
  canWrite: boolean
  onCreate: () => void
  queries: UseQueryResult<unknown>[]
  showRetired: boolean
  onShowRetired: (v: boolean) => void
  /** Rows currently listed (the tools row shows the count). The count is also what tells the screen
   *  whether the empty right pane is drawn: it is drawn only when the list holds a record. */
  count: number
  /** The text of the search field of the list; the list is filtered over the loaded rows. */
  search: string
  onSearch: (v: string) => void
  /** The detail panel (an `OrgDetail`) or null while nothing is open. */
  detail: ReactNode | null
  /** Escape closes the panel; false while a dialog is open (the dialog takes the key). */
  escapeCloses: boolean
  onClosePanel: () => void
  /** Dialogs of the screen. */
  children?: ReactNode
  master: ReactNode
  /** T-1946: first row of the list; ListDetail asks to open it the first time (wide host, nothing open). */
  defaultSelectId?: string | null
  onDefaultSelect?: (id: string) => void
}

/** The master column: skeleton while loading, a banner with Retry on a failed load, the content otherwise. */
function MasterBody(props: { queries: UseQueryResult<unknown>[]; children: ReactNode }) {
  const intl = useIntl()
  const failed = props.queries.find((q) => q.isError)
  if (failed) {
    if (isServerBusy(failed.error)) {
      return <FetchError busy onRetry={() => props.queries.forEach((q) => void q.refetch())} />
    }
    return (
      <Banner
        tone="danger"
        action={
          <Button
            variant="ghost"
            size="sm"
            onClick={() => props.queries.forEach((q) => void q.refetch())}
            data-testid="org-retry"
          >
            {intl.formatMessage({ id: 'org.common.retry' })}
          </Button>
        }
      >
        {intl.formatMessage({ id: 'org.common.loadError' })}
      </Banner>
    )
  }
  if (props.queries.some((q) => q.isPending)) {
    return (
      <div className="lf-form" aria-busy="true" data-testid="org-skeleton">
        {[0, 1, 2, 3, 4].map((i) => (
          <Skeleton key={i} width={i % 2 === 0 ? '80%' : '60%'} />
        ))}
      </div>
    )
  }
  return (
    <>
      {anyTruncated(props.queries) && <TruncatedNotice messageId="org.common.truncated" count={MAX_ROWS} />}
      {props.children}
    </>
  )
}

/** The search of the list: one field above the tools row (design rule 20: the search comes first in the
 *  filter area). It filters the rows that are already in the browser, so it never calls the server.
 *  Escape in the field clears the text and does NOT close the panel: the key stops here. */
function OrgSearch(props: { value: string; onChange: (v: string) => void }) {
  const intl = useIntl()
  const locale = useOrgLocale()
  return (
    <Field
      label={intl.formatMessage({ id: 'org.common.search' })}
      locale={locale}
      width="m"
      trailing={
        props.value !== '' ? (
          <Button
            variant="ghost"
            size="sm"
            iconOnly
            label={intl.formatMessage({ id: 'org.common.clearSearch' })}
            icon={<X className="lf-icon" aria-hidden="true" />}
            onClick={() => props.onChange('')}
            data-testid="org-search-clear"
          />
        ) : undefined
      }
    >
      <input
        type="search"
        value={props.value}
        onChange={(e) => props.onChange(e.target.value)}
        onKeyDown={(e) => {
          if (e.key !== 'Escape' || props.value === '') return
          e.stopPropagation()
          props.onChange('')
        }}
        data-testid="org-search"
      />
    </Field>
  )
}

export function OrgScreen(props: OrgScreenProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const loaded = !props.queries.some((q) => q.isPending || q.isError)
  // A fragment: the page's grid (`.lf-content` of the shell) spaces the header, the panel row and the toasts.
  return (
    <>
      <PageHeader
        eyebrow={t('org.common.eyebrow')}
        title={props.title}
        lede={props.lede}
        actions={
          props.canWrite ? (
            <Button
              variant="primary"
              size="md"
              icon={<Plus className="lf-icon" aria-hidden="true" />}
              onClick={props.onCreate}
              data-testid="org-create"
            >
              {props.createLabel}
            </Button>
          ) : undefined
        }
      />
      <ListDetail
        kind="tree"
        screen={props.screen}
        defaultSelectId={props.defaultSelectId ?? null}
        onDefaultSelect={props.onDefaultSelect}
        detailOpen={props.detail !== null}
        onClose={props.onClosePanel}
        escapeCloses={props.escapeCloses}
        listLabel={props.title}
        tools={
          <>
            {loaded && <OrgSearch value={props.search} onChange={props.onSearch} />}
            <div className="lf-btn-row lf-btn-row--between" data-testid="org-retired-row">
              <Checkbox label={t('org.common.showRetired')} checked={props.showRetired} onChange={props.onShowRetired} />
              {loaded && (
                <span className="caption lf-faint" data-testid="org-count">
                  {intl.formatMessage({ id: 'org.common.count' }, { count: props.count })}
                </span>
              )}
            </div>
          </>
        }
        list={<MasterBody queries={props.queries}>{props.master}</MasterBody>}
        detail={props.detail ?? <></>}
        empty={
          // The empty right pane is drawn only when the list holds a record and nothing is selected
          // (finding N5): a list that is empty draws ONE state, in the list pane, and the right pane
          // draws nothing at all.
          props.count > 0 ? (
            <div className="lf-card__body">
              <EmptyState
                kind="nothingSelected"
                data-testid="org-pick"
                title={t('org.common.pick')}
                text={t('org.common.pickText')}
              />
            </div>
          ) : (
            <></>
          )
        }
      />
      {props.children}
    </>
  )
}

/** The empty list of an Organization screen: ONE state, drawn in the list pane (design rule 25).
 *  Its cause decides the state: a unit filter chosen (the server applies it, so an empty list there
 *  does not mean that no record exists) or a search typed gives the kind noMatch and the action that
 *  clears it; nothing filtered the list gives the kind none and the create action. The kind none
 *  therefore applies only with no filter and no search. */
export function OrgEmptyList(props: {
  /** The title of the kind none: the list on screen ("No legal companies yet"). */
  title: string
  /** The text of the search (empty when no search is typed). */
  search: string
  /** The unit chosen in the filter of the screens of the positions and the employees (none when the
   *  filter is empty). Its name is named by the text of the noMatch. */
  unit?: { id: string; name: string }
  canWrite: boolean
  createLabel: string
  onCreate: () => void
  onClearSearch: () => void
  onClearUnit?: () => void
}) {
  const intl = useIntl()
  if (props.unit && props.unit.id !== '') {
    return (
      <EmptyState
        kind="noMatch"
        data-testid="org-no-match"
        title={intl.formatMessage({ id: 'org.common.noMatch' })}
        text={intl.formatMessage({ id: 'org.common.noMatchUnit' }, { unit: props.unit.name })}
        action={
          <Button variant="secondary" size="md" onClick={props.onClearUnit} data-testid="org-clear-filter">
            {intl.formatMessage({ id: 'org.common.clearFilter' })}
          </Button>
        }
      />
    )
  }
  if (props.search !== '') {
    return (
      <EmptyState
        kind="noMatch"
        data-testid="org-no-match"
        title={intl.formatMessage({ id: 'org.common.noMatch' })}
        text={intl.formatMessage({ id: 'org.common.noMatchText' }, { query: props.search })}
        action={
          <Button variant="secondary" size="md" onClick={props.onClearSearch} data-testid="org-clear-search">
            {intl.formatMessage({ id: 'org.common.clearSearch' })}
          </Button>
        }
      />
    )
  }
  return (
    <EmptyState
      kind="none"
      data-testid="org-empty"
      title={props.title}
      action={
        props.canWrite ? (
          <Button variant="primary" size="md" onClick={props.onCreate} data-testid="org-empty-create">
            {props.createLabel}
          </Button>
        ) : undefined
      }
    />
  )
}

/** The record panel: header (path, title, status, actions, close) and the form as its body. */
export function OrgDetail(props: {
  title: string
  path?: string
  status?: ReactNode
  actions?: ReactNode
  onClose: () => void
  children: ReactNode
}) {
  const intl = useIntl()
  return (
    <div data-testid="org-detail">
      <DetailHeader
        title={props.title}
        path={props.path}
        status={props.status}
        actions={
          <>
            {props.actions}
            <Button
              variant="ghost"
              size="sm"
              iconOnly
              label={intl.formatMessage({ id: 'org.common.close' })}
              icon={<X className="lf-icon" aria-hidden="true" />}
              onClick={props.onClose}
              data-testid="org-close"
            />
          </>
        }
      />
      <div className="lf-card__body">{props.children}</div>
    </div>
  )
}

/** The list or tree of the master column. `nodes` may be nested (units) or flat (companies, sites). */
export function OrgTree(props: {
  label: string
  nodes: TreeNode[]
  selectedId: string | null
  showRetired: boolean
  expandedIds: ReadonlyArray<string>
  onSelect: (id: string) => void
  onToggle: (id: string) => void
}) {
  const intl = useIntl()
  return (
    <TreeView
      aria-label={props.label}
      nodes={props.nodes}
      selectedId={props.selectedId}
      expandedIds={props.expandedIds}
      showRetired={props.showRetired}
      onSelect={props.onSelect}
      onToggle={props.onToggle}
      labels={{
        expand: intl.formatMessage({ id: 'org.common.expand' }),
        collapse: intl.formatMessage({ id: 'org.common.collapse' }),
        retired: intl.formatMessage({ id: 'org.common.retired' }),
        loading: intl.formatMessage({ id: 'org.common.loading' }),
      }}
    />
  )
}

/** The form of the panel: fields as children, then Save and Cancel with the unsaved-changes hint.
 *  A retired record is shown read-only (`readOnly`): no Save.
 *
 *  REQ-961: the Save is never inert. A press on a form whose required field holds no value writes
 *  nothing: the focus moves to the first wrong field, its error is drawn and a form of more than five
 *  fields draws the summary at its top. The block that exists for a missing required reference
 *  (`saveDisabled`, REQ-959 criterion 9) stays: the screen says why. */
export function OrgForm(props: {
  label: string
  error?: ReactNode
  readOnly?: boolean
  /** Save is not offered yet (a required reference is missing); the form says why. */
  saveDisabled?: boolean
  dirty: boolean
  saving: boolean
  /** The rule of the required fields of the form (REQ-961). */
  rule?: FormRequired
  /** The ref of the form element: the focus and the summary find the control of a field in it. */
  formRef?: RefObject<HTMLFormElement>
  onSubmit: () => void
  onCancel: () => void
  children: ReactNode
}) {
  const intl = useIntl()
  const locale = useOrgLocale()
  const msgs = useFormMessages(locale)
  const wrong = props.rule?.missing ?? []
  const summaryTitle = useSummaryTitle(wrong.length, locale)
  return (
    <form
      className="lf-form"
      aria-label={props.label}
      ref={props.formRef}
      onSubmit={(e) => {
        e.preventDefault()
        if (props.readOnly || props.saveDisabled) return
        props.onSubmit()
      }}
    >
      {props.rule && props.rule.attempted && props.rule.count > 5 && (
        <FormErrorSummary
          title={summaryTitle}
          errors={wrong.map((f) => ({ name: f.name, text: fieldErrorText(f.label, msgs.requiredReason) }))}
          formRef={props.formRef}
        />
      )}
      {props.error}
      {props.children}
      {!props.readOnly && (
        <FormActions
          locale={locale}
          dirty={props.dirty}
          saving={props.saving}
          primary={
            <Button variant="primary" size="md" type="submit" disabled={props.saving || props.saveDisabled} data-testid="org-save">
              {intl.formatMessage({ id: 'org.common.save' })}
            </Button>
          }
          secondary={
            <Button variant="ghost" size="md" onClick={props.onCancel} data-testid="org-cancel">
              {intl.formatMessage({ id: 'org.common.cancel' })}
            </Button>
          }
        />
      )}
    </form>
  )
}

/** Active / Retired as a StatusPill (a word and a glyph, never colour alone). */
export function OrgStatus({ active }: { active: boolean }) {
  const intl = useIntl()
  return active ? (
    <StatusPill tone="success" glyph="dot">
      {intl.formatMessage({ id: 'org.common.active' })}
    </StatusPill>
  ) : (
    <StatusPill tone="neutral" glyph="dash">
      {intl.formatMessage({ id: 'org.common.retired' })}
    </StatusPill>
  )
}
