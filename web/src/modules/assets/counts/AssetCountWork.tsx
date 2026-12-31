/** AssetCountWork — REQ-822. The panels below the facts of an order, only what fits its state. K7b: the count sheet
 *  (open; scan, lines, found item, entry log, close; print and paper signatures). K7c adds the result. A person without
 *  `AssetsCountRecord` sees the panels without the actions; the server decides who is the chair. */
import { useRef, useState, type RefObject } from 'react'
import { useIntl } from 'react-intl'
import { useAccess } from '@/auth/access/useAccess'
import { ASSETS_COUNT_RECORD } from '../assetsPermissions'
import { assetCountsApi, type AssetCountOrder } from './assetCounts.api'
import { reasonOf } from './assetCountsModel'
import { CountEntryLog } from './CountEntryLog'
import { CountFoundItemForm } from './CountFoundItemForm'
import { CountLinesPanel } from './CountLinesPanel'
import { CountResultPanel } from './CountResultPanel'
import { CountScanPanel } from './CountScanPanel'
import { CountSheetPrintMenu } from './CountSheetPrintMenu'
import { CountSheetSignPanel } from './CountSheetSignPanel'
import { CountStateAction } from './CountStateAction'
import { useAllPages, useCountEntries, useCountLines } from './useCountSheet'

function Counting({ order, canRecord }: { order: AssetCountOrder; canRecord: boolean }) {
  const { userId } = useAccess()
  const lines = useCountLines(order.id)
  const entries = useCountEntries(order.id)
  const [scanned, setScanned] = useState<number | null>(null)
  const [refusedClose, setRefusedClose] = useState(false)
  const scanRef: RefObject<HTMLInputElement> = useRef<HTMLInputElement>(null)
  // The caller's last place scan of the log; unknown (undefined) until the whole log is loaded.
  const logComplete = useAllPages(entries)
  const knownPlace = logComplete
    ? ([...entries.rows].reverse().find((e) => e.scan_outcome === 'location_set' && e.entered_by === userId)?.location_id ?? null)
    : undefined
  const uncounted = refusedClose ? (lines.rows.find((l) => l.counted_quantity === null)?.line_no ?? null) : null
  return (
    <div className="lf-countwork">
      {canRecord && <CountScanPanel orderId={order.id} knownPlaceId={knownPlace} onLine={setScanned} inputRef={scanRef} />}
      <CountLinesPanel
        orderId={order.id}
        lines={lines}
        editable={canRecord}
        scannedLine={scanned}
        uncountedLine={uncounted}
        onAnswered={() => scanRef.current?.focus({ preventScroll: true })}
        progress
      />
      {canRecord && <CountFoundItemForm order={order} />}
      <CountEntryLog entries={entries} />
      {canRecord && (
        <CountStateAction
          kind="close"
          call={() => {
            setRefusedClose(false)
            return assetCountsApi.close(order.id)
          }}
          onRefused={(err) => setRefusedClose(reasonOf(err) === 'lines_not_counted')}
        />
      )}
    </div>
  )
}

function Closed({ order, canRecord }: { order: AssetCountOrder; canRecord: boolean }) {
  const lines = useCountLines(order.id)
  return (
    <>
      <CountLinesPanel orderId={order.id} lines={lines} editable={false} />
      {order.status === 'counted' && canRecord && <CountSheetSignPanel order={order} lines={lines} />}
    </>
  )
}

export function AssetCountWork({ order }: { order: AssetCountOrder }) {
  const intl = useIntl()
  const { can } = useAccess()
  const canRecord = can(ASSETS_COUNT_RECORD)
  if (order.status === 'ordered') {
    return canRecord ? (
      <div className="lf-countwork">
        <CountStateAction
          kind="open"
          call={() => assetCountsApi.open(order.id)}
          extraBody={order.freeze_locations ? intl.formatMessage({ id: 'assets.sheet.confirm.open.freeze' }) : undefined}
        />
      </div>
    ) : null
  }
  if (order.status === 'counting') return <Counting order={order} canRecord={canRecord} />
  // From the closed sheet on the sheet can be printed; a cancelled count keeps what was counted.
  const opened = order.status === 'counted' || (order.status === 'cancelled' && !!order.cut_off_at)
  if (!opened && !order.sheet_document_id) return null
  return (
    <div className="lf-countwork">
      {order.sheet_document_id && (
        <div>
          <CountSheetPrintMenu orderId={order.id} />
        </div>
      )}
      {opened && <Closed order={order} canRecord={canRecord} />}
      {(order.status === 'sheet_signed' || order.status === 'signed') && <CountResultPanel order={order} />}
    </div>
  )
}
