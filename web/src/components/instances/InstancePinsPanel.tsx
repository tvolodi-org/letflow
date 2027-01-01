/** InstancePinsPanel — dependency-version/provenance list for a case (REQ-399)
 *
 *  Mounted inside InstanceDetailPage.tsx alongside AttachmentPanel — same
 *  "one focused panel component per concern, own query, own
 *  QueryStateBoundary" pattern that page already follows. See
 *  lib/letflow/design/req399-instance-pin-provenance.md §4.
 */
import { useState } from 'react'
import { useQueryClient } from '@tanstack/react-query'
import { useInstancePins } from '@/hooks/useInstancePins'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { QueryStateBoundary } from '@/components/ui/QueryStateBoundary'
import { DataTable, type DataTableColumn } from '@/components/ui/DataTable'
import { Button } from '@/components/ui/Button'
import { classifyError, type RendererState } from '@/utils/classifyError'
import { getRetryAfterSeconds } from '@/utils/getRetryAfterSeconds'
import { RebindPinDialog } from './RebindPinDialog'
import type { EffectivePin, EffectivePinSource, EffectivePinKind } from '@/types/api'
import { useInstancePanelsText } from './instancePanelsMessages'

interface InstancePinsPanelProps {
  instanceId: string
}

interface PinRow {
  key: string
  pin: EffectivePin
}

// PinResolver's exact four source() values (pin_resolver.ex) — this
// `Record<EffectivePinSource, string>` mapped type makes a missing or extra
// taxonomy key a compile error, structurally enforcing AC4's "no fifth
// bucket invented, no taxonomy value silently dropped."
const SOURCE_LABEL_KEYS: Record<EffectivePinSource, string> = {
  resolved: 'instances.pins.source.resolved',
  override: 'instances.pins.source.override',
  inherited: 'instances.pins.source.inherited',
  rebound: 'instances.pins.source.rebound',
}

const KIND_LABEL_KEYS: Record<EffectivePinKind, string> = {
  catalog_entry: 'instances.pins.kind.catalog_entry',
  module: 'instances.pins.kind.module',
  variable_schema: 'instances.pins.kind.variable_schema',
}

export function InstancePinsPanel({ instanceId }: InstancePinsPanelProps) {
  const t = useInstancePanelsText()
  const pinsQuery = useInstancePins(instanceId)
  const queryClient = useQueryClient()
  const tenantKeys = useTenantScopedQueryKeys().instances
  const [rebindTarget, setRebindTarget] = useState<EffectivePin | null>(null)

  const rendererState: RendererState = pinsQuery.isLoading
    ? 'loading'
    : pinsQuery.isError
      ? classifyError(pinsQuery.error)
      : 'success'

  const pins: EffectivePin[] = pinsQuery.data?.pins ?? []
  const hasPins = pins.length > 0

  // REQ-432 — on a successful rebind, invalidate every screen that could
  // show stale pin/history state: the pins panel itself, the History tab's
  // events query, and the Timeline query (also the actor-name join source
  // EventHistoryPanel uses — see its own design §4). Uses the broad
  // `instances.all()` prefix (same convention useCancelInstance already
  // uses) rather than each individually-keyed query, since `events`/
  // `timeline`'s own key builders require filter/cursor/page-size
  // arguments this success handler has no specific value for.
  function handleRebindSuccess() {
    queryClient.invalidateQueries({ queryKey: tenantKeys.all() })
  }

  const columns: DataTableColumn<PinRow>[] = [
    { id: 'ref', header: t('instances.pins.col.dependency'), accessor: (row) => row.pin.ref },
    { id: 'kind', header: t('instances.pins.col.kind'), accessor: (row) => t(KIND_LABEL_KEYS[row.pin.kind]) },
    { id: 'version', header: t('instances.pins.col.version'), accessor: (row) => row.pin.version },
    { id: 'source', header: t('instances.pins.col.source'), accessor: (row) => t(SOURCE_LABEL_KEYS[row.pin.source]) },
    {
      id: 'actions',
      header: '',
      accessor: (row) => (
        <Button variant="secondary" size="sm" onClick={() => setRebindTarget(row.pin)}>
          {t('instances.pins.rebind')}
        </Button>
      ),
    },
  ]

  const rows: PinRow[] = pins.map((pin) => ({ key: `${pin.kind}:${pin.ref}`, pin }))

  return (
    <section data-testid="instance-pins-panel">
      <QueryStateBoundary
        state={rendererState}
        onRetry={() => { void pinsQuery.refetch() }}
        rateLimitRetryAfter={rendererState === 'rate-limit' ? getRetryAfterSeconds(pinsQuery.error) : undefined}
      >
        {hasPins ? (
          <DataTable columns={columns} data={rows} emptyMessage={t('instances.pins.empty')} />
        ) : (
          <p style={{ color: 'var(--text-secondary)' }}>{t('instances.pins.empty')}</p>
        )}
      </QueryStateBoundary>

      <RebindPinDialog
        open={rebindTarget !== null}
        instanceId={instanceId}
        pin={rebindTarget}
        onClose={() => setRebindTarget(null)}
        onSuccess={handleRebindSuccess}
      />
    </section>
  )
}
