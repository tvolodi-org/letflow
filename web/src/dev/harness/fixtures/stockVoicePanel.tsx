/** T-3671 harness states: the voice panel hint per form kind and the blocked-microphone fix text. */
import { useState, type ReactElement } from 'react'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { PostVoiceDialog } from '@/modules/stock/voice/PostVoiceDialog'
import { VoicePanel } from '@/modules/stock/voice/VoicePanel'
import { emptyForm, type DocKind } from '@/modules/stock/documents/documentsModel'
import type { HarnessScreen } from '../types'

function Host({ kind, blocked }: { kind: DocKind; blocked: boolean }): ReactElement {
  const [form, setForm] = useState(() => emptyForm(kind))
  if (blocked) {
    Object.defineProperty(navigator, 'permissions', {
      configurable: true,
      value: { query: async () => ({ state: 'denied' }) },
    })
  }
  return (
    <StockIntlProvider>
      <div style={{ maxWidth: 720, padding: 16 }}>
        <VoicePanel kind={kind} form={form} onForm={setForm} catalog={{ baseUomId: () => undefined }} onSave={async () => true} saveFirst={async () => null} />
      </div>
    </StockIntlProvider>
  )
}

const screen = (name: string, kind: DocKind, blocked = false): HarnessScreen => ({
  name, routes: [], render: () => <Host kind={kind} blocked={blocked} />,
})

export const stockVoicePanelScreens: HarnessScreen[] = [
  screen('stock-voice-hint-receipt', 'receipt'),
  screen('stock-voice-hint-issue', 'issue'),
  screen('stock-voice-blocked', 'receipt', true),
]

/** T-3584: the confirmation dialogue in its training form (summary, question, large Confirm / Cancel). */
export const stockVoicePostScreens: HarnessScreen[] = [
  { name: 'stock-voice-post-training', routes: [], render: () => (
    <StockIntlProvider><PostVoiceDialog lang="ru" audio={null} saveFirst={async () => null} practice="Провести документ: приход, краска-0364, 15 шт. Скажите «Подтверждаю»." onClose={() => undefined} /></StockIntlProvider>) },
]
