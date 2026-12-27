/** T-3671 harness states: the voice panel hint per form kind and the blocked-microphone fix text. */
import { useEffect, useState, type ReactElement } from 'react'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { PostVoiceDialog } from '@/modules/stock/voice/PostVoiceDialog'
import { POST_PRACTICE } from '@/modules/stock/voice/voiceStrings'
import { VoicePanel } from '@/modules/stock/voice/VoicePanel'
import { emptyForm, type DocKind } from '@/modules/stock/documents/documentsModel'
import type { HarnessScreen } from '../types'

/** save: the panel hears the typed phrase 'сохрани' and shows Сохранено (true) or the refusal (false). */
function Host({ kind, blocked, save, open }: { kind: DocKind; blocked: boolean; save?: boolean; open?: boolean }): ReactElement {
  const [form, setForm] = useState(() => emptyForm(kind))
  useEffect(() => {
    if (!open) return
    const id = window.setTimeout(() => document.querySelector<HTMLButtonElement>('[data-testid="voice-options"]')?.click(), 0)
    return () => window.clearTimeout(id)
  }, [open])
  useEffect(() => {
    if (save === undefined) return
    const id = window.setTimeout(() => {
      document.querySelector<HTMLButtonElement>('[data-testid="voice-options"]')?.click()
    }, 0)
    const id2 = window.setTimeout(() => {
      const input = document.querySelector<HTMLInputElement>('[data-testid="voice-typed"]')
      if (!input) return
      Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value')?.set?.call(input, 'сохрани документ')
      input.dispatchEvent(new Event('input', { bubbles: true }))
      window.setTimeout(() => document.querySelector<HTMLButtonElement>('[data-testid="voice-typed-send"]')?.click(), 30)
    }, 40)
    return () => { window.clearTimeout(id); window.clearTimeout(id2) }
  }, [save])
  if (blocked) {
    Object.defineProperty(navigator, 'permissions', {
      configurable: true,
      value: { query: async () => ({ state: 'denied' }) },
    })
  }
  return (
    <StockIntlProvider>
      <div style={{ maxWidth: 720, padding: 16 }}>
        <VoicePanel kind={kind} form={form} onForm={setForm} catalog={{ baseUomId: () => undefined }} onSave={async () => (save !== false ? 'saved' : 'invalid')} saveFirst={async () => null} />
      </div>
    </StockIntlProvider>
  )
}

const saveRoute = {
  match: (p: string) => p.endsWith('/voice/draft-text'),
  reply: () => ({ status: 200, body: { kind: 'receipt', items: [], transcript: 'сохрани документ', command: 'save' } }),
}
const screen = (name: string, kind: DocKind, blocked = false, save?: boolean, open = false): HarnessScreen => ({
  name, routes: save === undefined ? [] : [saveRoute], render: () => <Host kind={kind} blocked={blocked} save={save} open={open} />,
})

export const stockVoicePanelScreens: HarnessScreen[] = [
  screen('stock-voice-collapsed', 'receipt'),
  screen('stock-voice-options-open', 'receipt', false, undefined, true),
  screen('stock-voice-hint-receipt', 'receipt', false, undefined, true),
  screen('stock-voice-hint-issue', 'issue', false, undefined, true),
  screen('stock-voice-blocked', 'receipt', true),
  screen('stock-voice-save-done', 'receipt', false, true),
  screen('stock-voice-save-failed', 'receipt', false, false),
]

function Training(): ReactElement {
  return <PostVoiceDialog lang="ru" audio={null} saveFirst={async () => null} practice={POST_PRACTICE.ru} onClose={() => undefined} />
}

/** T-3584: the confirmation dialogue in its training form (summary, question, large Confirm / Cancel). */
export const stockVoicePostScreens: HarnessScreen[] = [
  { name: 'stock-voice-post-failed', routes: [], render: () => (
    <StockIntlProvider><PostVoiceDialog lang="ru" audio={new Blob(['x'])} saveFirst={async () => null} onClose={() => undefined} /></StockIntlProvider>) },
  { name: 'stock-voice-post-training', routes: [], render: () => (
    <StockIntlProvider><Training /></StockIntlProvider>) },
]
