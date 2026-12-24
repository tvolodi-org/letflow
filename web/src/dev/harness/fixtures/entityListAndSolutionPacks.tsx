/** Harness fixtures of the entity list browser and of the solution-pack update screens (T-5193).
 *
 *  Dev only, invented data:
 *  - `entity-list-browser`: the records of a type with the filter, the sort and the page-size
 *    controls and the result table.
 *  - `solution-pack-update-launcher`: the entry point of a pack update (the pack id, the pasted
 *    pack document, the review button).
 *  - `solution-pack-update-review`: the review screen of a pack update. Its capture shows the
 *    empty state of the screen (the harness cannot carry the navigation state of the launcher:
 *    a second <Router> is not allowed inside the harness's own router, and the harness's own
 *    <Routes> matches a fixed location).
 *  - `solution-pack-update-review-groups`: the two shared components of the review screen (the
 *    group list with its decision controls and the apply gate) in the composition the review
 *    screen renders them in.
 *
 *  The review screen reads its input from the navigation state of the launcher, so the fixture
 *  puts that state on the location before the screen reads it (a second <Router> is not allowed
 *  inside the harness's own router). */
import { useEffect, useRef, useState } from 'react'
import { useNavigate } from 'react-router-dom'
import type { AccessState } from '@/auth/access/types'
import EntityListBrowserPage from '@/pages/entities/EntityListBrowserPage'
import SolutionPackUpdateLauncherPage from '@/pages/solution-packs/SolutionPackUpdateLauncherPage'
import SolutionPackUpdateReviewPage from '@/pages/solution-packs/SolutionPackUpdateReviewPage'
import { UpdateReviewGroupList } from '@/components/solution-packs/UpdateReviewGroupList'
import { UpdateApplyGate } from '@/components/solution-packs/UpdateApplyGate'
import { EntitiesIntlProvider } from '@/i18n/EntitiesIntlProvider'
import type { PackResolutionChoice, PackUpdateReviewEntry } from '@/api/solutionPacks'
import type { FixtureRoute, HarnessScreen } from '../types'
import { inShell } from './listDetailSlice5'

const ENTITY_ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['EntitiesViewsManage'] },
}

const PACK_ACCESS: AccessState = {
  status: 'ready',
  info: { roles: [], platform_tenant: false, permissions: ['ModulesManage', 'SolutionOverridesManage'] },
}

const definition = {
  id: 'def-catalog-item',
  name: 'catalog_item',
  display_name: 'Catalog items',
  definition: {
    name: 'catalog_item',
    display_name: 'Catalog items',
    fields: [
      { name: 'code', type: 'string', required: true, queried: true },
      { name: 'name', type: 'string', required: true, queried: true },
      { name: 'quantity', type: 'decimal', queried: true },
    ],
  },
  content_hash: 'hash-catalog-item',
  logical_shape_version: '1',
  artifact_version_id: 'artifact-catalog-item',
  status: 'active',
  inserted_at: '2026-12-01T00:00:00Z',
}

const rows = [
  {
    record_id: 'rec-1',
    entity_type: 'catalog_item',
    field_values: { code: 'LOT-2611-A', name: 'Warehouse lot A', quantity: '12' },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 3,
  },
  {
    record_id: 'rec-2',
    entity_type: 'catalog_item',
    field_values: { code: 'LOT-2611-B', name: 'Warehouse lot B', quantity: '7' },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 4,
  },
  {
    record_id: 'rec-3',
    entity_type: 'catalog_item',
    field_values: { code: 'LOT-2612-A', name: 'Warehouse lot C', quantity: '21' },
    deleted: false,
    entity_def_version: '1',
    last_event_global_seq: 5,
  },
]

const entityRoutes: FixtureRoute[] = [
  {
    match: (p, m) => m === 'GET' && p === '/api/v1/entities/definitions/active/catalog_item',
    reply: () => ({ status: 200, body: definition }),
  },
  {
    match: (p, m) => m === 'GET' && p === '/api/v1/entity-views',
    reply: () => ({ status: 200, body: { items: [] } }),
  },
  {
    match: (p, m) => m === 'POST' && p === '/api/v1/entities/query',
    reply: (s) => {
      if (s === 'error') return { status: 500, body: { title: 'internal_error', status: 500 } }
      if (s === 'empty') return { status: 200, body: { items: [], next_cursor: null } }
      return { status: 200, body: { items: rows, next_cursor: null } }
    },
  },
]

const packRoutes: FixtureRoute[] = [
  {
    match: (p, m) => m === 'POST' && p === '/api/v1/solution-packs/pack-42/update-review',
    reply: (s) => {
      if (s === 'error') return { status: 500, body: { title: 'internal_error', status: 500 } }
      if (s === 'empty') {
        return {
          status: 200,
          body: { pack_id: 'pack-42', target_version: '2.0.0', entries: [], has_unresolved_conflicts: false },
        }
      }
      return {
        status: 200,
        body: {
          pack_id: 'pack-42',
          target_version: '2.0.0',
          entries: [
            { artefact_type: 'process_definition', artefact_id: 'invoice-issue', classification: 'unchanged', resolved: true },
            { artefact_type: 'process_definition', artefact_id: 'invoice-payment', classification: 'safe_to_update', resolved: true },
            { artefact_type: 'process_definition', artefact_id: 'invoice-delivery', classification: 'local_only', resolved: true },
            { artefact_type: 'process_definition', artefact_id: 'invoice-close', classification: 'both_sides_conflict', resolved: false },
          ],
          has_unresolved_conflicts: true,
        },
      }
    },
  },
]

/** The navigation state the launcher hands to the review screen. */
const reviewState = {
  targetVersion: '2.0.0',
  theirsArtefacts: [],
  incomingArtefacts: [],
}

/** The review screen reads the launcher state from the location; the fixture puts it there. */
function ReviewHost(): React.ReactElement {
  const navigate = useNavigate()
  const placed = useRef(false)
  useEffect(() => {
    if (placed.current) return
    placed.current = true
    navigate(window.location.pathname, { state: reviewState, replace: true })
  }, [navigate])
  return <SolutionPackUpdateReviewPage />
}

/** The entries of the review: the groups of the group list. */
const reviewEntries: PackUpdateReviewEntry[] = [
  { artefact_type: 'process_definition', artefact_id: 'invoice-issue', classification: 'unchanged', resolved: true },
  { artefact_type: 'process_definition', artefact_id: 'invoice-payment', classification: 'safe_to_update', resolved: true },
  { artefact_type: 'process_definition', artefact_id: 'invoice-delivery', classification: 'local_only', resolved: true },
  { artefact_type: 'process_definition', artefact_id: 'invoice-close', classification: 'both_sides_conflict', resolved: false },
]

/** The two shared components of the review screen, in the composition the screen uses.
 *  (The review screen itself reads its input from the navigation state of the launcher, so the
 *  harness cannot drive it end to end; the components are shown as the screen shows them.) */
function ReviewGroupsHost(): React.ReactElement {
  const [choices, setChoices] = useState(new Map<string, PackResolutionChoice>())
  const unresolved = reviewEntries.filter((e) => !e.resolved).length
  return (
    <div style={{ display: 'flex', flexDirection: 'column', gap: '1.25rem', padding: '1rem' }}>
      <UpdateReviewGroupList
        entries={reviewEntries}
        resolutionChoices={choices}
        onChooseResolution={(artefactType, artefactId, choice) =>
          setChoices((prev) => new Map(prev).set(`${artefactType}:${artefactId}`, choice))
        }
        attribution={new Map()}
        appliedEntries={null}
      />
      <UpdateApplyGate
        hasUnresolvedConflicts={unresolved > 0}
        unresolvedCount={unresolved}
        onApply={() => undefined}
        applyState="idle"
        blockedDetail={null}
        applyAllowed
      />
    </div>
  )
}

export const entityListAndSolutionPackScreens: HarnessScreen[] = [
  {
    name: 'entity-list-browser',
    initialPath: '/entities/catalog_item',
    routePattern: '/entities/:entityType',
    routes: entityRoutes,
    render: inShell(ENTITY_ACCESS, <EntityListBrowserPage />),
  },
  {
    name: 'solution-pack-update-launcher',
    initialPath: '/solution-packs',
    routePattern: '/solution-packs',
    routes: [],
    render: inShell(PACK_ACCESS, <SolutionPackUpdateLauncherPage />),
  },
  {
    name: 'solution-pack-update-review',
    initialPath: '/solution-packs/pack-42/update-review',
    routePattern: '/solution-packs/:packId/update-review',
    routes: packRoutes,
    render: inShell(PACK_ACCESS, <ReviewHost />),
  },
  {
    name: 'solution-pack-update-review-groups',
    initialPath: '/solution-packs/pack-42/update-review',
    routePattern: '/solution-packs/:packId/update-review',
    routes: packRoutes,
    render: inShell(PACK_ACCESS, (
      <EntitiesIntlProvider>
        <ReviewGroupsHost />
      </EntitiesIntlProvider>
    )),
  },
]
