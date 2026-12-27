/** Harness fixtures of the web voice panel settings (T-3564): the toggle mode with its pause choice and the hold
 *  mode with the big target. Listening (the level bar) needs a real microphone and is proved by voiceLevelPanel.test. */
import { useEffect } from 'react'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { emptyForm } from '@/modules/stock/documents/documentsModel'
import { VoicePanel } from '@/modules/stock/voice/VoicePanel'
import type { HarnessScreen } from '../types'

function Panel({ mode, open }: { mode: 'toggle' | 'hold'; open: boolean }) {
  useEffect(() => { if (!open) return; const id = window.setTimeout(() => document.querySelector<HTMLButtonElement>('[data-testid="voice-options"]')?.click(), 0); return () => window.clearTimeout(id) }, [open])
  try { localStorage.setItem('letflow.voice_mode', mode) } catch { /* preference only */ }
  return <StockIntlProvider><VoicePanel kind="receipt" form={emptyForm('receipt')} onForm={() => {}} catalog={{ baseUomId: () => undefined }} /></StockIntlProvider>
}
const panel = (mode: 'toggle' | 'hold', open = true) => () => <Panel mode={mode} open={open} />
export const voiceModeScreens: HarnessScreen[] = [
  { name: 'voice-mode-toggle', routes: [], render: panel('toggle') },
  { name: 'voice-mode-hold', routes: [], render: panel('hold') },
  { name: 'voice-mode-hold-collapsed', routes: [], render: panel('hold', false) },
  { name: 'voice-mode-toggle-collapsed', routes: [], render: panel('toggle', false) },
]
