/** Harness fixtures of the web voice panel settings (T-3564): the toggle mode with its pause choice and the hold
 *  mode with the big target. Listening (the level bar) needs a real microphone and is proved by voiceLevelPanel.test. */
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { emptyForm } from '@/modules/stock/documents/documentsModel'
import { VoicePanel } from '@/modules/stock/voice/VoicePanel'
import type { HarnessScreen } from '../types'

const panel = (mode: 'toggle' | 'hold') => () => {
  try { localStorage.setItem('letflow.voice_mode', mode) } catch { /* preference only */ }
  return <StockIntlProvider><VoicePanel kind="receipt" form={emptyForm('receipt')} onForm={() => {}} catalog={{ baseUomId: () => undefined }} /></StockIntlProvider>
}
export const voiceModeScreens: HarnessScreen[] = [
  { name: 'voice-mode-toggle', routes: [], render: panel('toggle') },
  { name: 'voice-mode-hold', routes: [], render: panel('hold') },
]
