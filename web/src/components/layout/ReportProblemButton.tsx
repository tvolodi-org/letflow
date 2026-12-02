/** The "Report a problem" button (T-1950): an icon in the top bar of every signed-in screen, or a text button in the
 *  crash panel (variant `labelled`: a primary button with the plain name, e.g. in an empty state) (then `crash` pre-fills the dialog). It owns the open flag; the dialog mounts only while open, so
 *  nothing else runs until the user clicks. Not permission-gated: every role may report. */
import { useRef, useState } from 'react'
import { MessageSquareWarning } from 'lucide-react'
import { Button } from '@/components/ui/Button'
import type { ReportImage } from '@/lib/problemReport/images'
import { takeScreenshot } from '@/lib/problemReport/screenShot'
import { ReportProblemDialog } from './ReportProblemDialog'
import { useReportProblemMessages } from './reportProblemMessages'

export function ReportProblemButton({ crash, variant = 'icon', testId }: { crash?: Error; variant?: 'icon' | 'text' | 'labelled'; testId?: string }) {
  const m = useReportProblemMessages()
  const [open, setOpen] = useState(false)
  const [shot, setShot] = useState<ReportImage | null>(null)
  const drawing = useRef(false)
  // The picture first, then the panel, which would cover the page (T-3565). The crash panel takes none.
  const openDialog = async (): Promise<void> => {
    if (open || drawing.current) return
    drawing.current = true
    setShot(crash ? null : await takeScreenshot())
    drawing.current = false
    setOpen(true)
  }
  return (
    <>
      {variant === 'icon' ? (
        <button
          type="button"
          className="lf-btn lf-btn--ghost lf-btn--icon"
          data-testid="topbar-report-problem"
          aria-label={m.button}
          title={m.button}
          onClick={() => void openDialog()}
        >
          <MessageSquareWarning className="lf-icon" aria-hidden="true" />
        </button>
      ) : variant === 'labelled' ? (
        <Button variant="primary" data-testid={testId ?? 'report-problem-labelled'} onClick={() => void openDialog()}>
          {m.button}
        </Button>
      ) : (
        <Button variant="secondary" data-testid="error-boundary-report" onClick={() => void openDialog()}>
          {m.crashButton}
        </Button>
      )}
      {open && <ReportProblemDialog crash={crash ?? null} screenshot={shot} onClose={() => setOpen(false)} />}
    </>
  )
}
