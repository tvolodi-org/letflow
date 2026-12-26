/** Harness fixtures of the field microphones of the stock document form (T-3568): the states that need no real
 *  microphone are seeded (a recording state is proved by FieldMic.test). One screen per state. */
import { useState } from 'react'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import { FieldMic, NoteMic } from '@/modules/stock/voice/FieldMic'
import { Field } from '@/components/ui/Field'
import { Select } from '@/components/ui/Select'
import { useIntl } from 'react-intl'
import type { HarnessScreen } from '../types'

const OPTIONS = [{ value: 'a', label: '0007 Склад А' }, { value: 'b', label: '0008 Склад Б' }, { value: 'c', label: '0009 Склад В' }]
const CHOICES = OPTIONS.map((o, i) => ({ id: o.value, code: `000${7 + i}`, name: o.label.slice(5) }))
type Seed = NonNullable<Parameters<typeof FieldMic>[0]['seed']>
function Place({ seed, picked }: { seed?: Seed; picked?: string }) {
  const intl = useIntl()
  const [v, setV] = useState(picked ?? '')
  return (
    <section style={{ maxWidth: 560, padding: 16 }}>
      <FieldMic target="location" field={intl.formatMessage({ id: 'stock.col.location' })} options={OPTIONS} onPick={setV} seed={seed}>
        {(mic) => (
          <>
            <Select label={intl.formatMessage({ id: 'stock.col.location' })} value={v} onChange={setV} options={OPTIONS} placeholder="-" trailing={mic.button} />
            {mic.block}
          </>
        )}
      </FieldMic>
    </section>
  )
}
function Note({ text, seed, max = 500 }: { text: string; seed?: { msg?: string; added?: string[] }; max?: number }) {
  const [v, setV] = useState(text)
  return (
    <section style={{ maxWidth: 560, padding: 16 }}>
      <NoteMic field="Примечание" value={v} max={max} onChange={setV} seed={seed}>
        {(mic) => (
          <>
            <Field label="Примечание" optional trailing={<span className="lf-trail">{mic.button}</span>}><textarea rows={2} value={v} onChange={(e) => setV(e.target.value)} /></Field>
            {mic.block}
          </>
        )}
      </NoteMic>
    </section>
  )
}
const screen = (name: string, el: () => JSX.Element): HarnessScreen => ({ name, routes: [], render: () => <StockIntlProvider>{el()}</StockIntlProvider> })
export const fieldMicScreens: HarnessScreen[] = [
  screen('field-mic-idle', () => <Place />),
  screen('field-mic-exact', () => <Place picked="a" seed={{ msg: 'Выбрано: 0007 Склад А' }} />),
  screen('field-mic-choices', () => <Place seed={{ choices: CHOICES }} />),
  screen('field-mic-none', () => <Place seed={{ msg: 'Я услышал: стеллаж двенадцать. Ничего не найдено, поле не изменено.' }} />),
  screen('field-mic-denied', () => <Place seed={{ error: 'mic.unavailable' }} />),
  screen('field-mic-off', () => <Place seed={{ error: 'err.off' }} />),
  screen('field-mic-note', () => <Note text="Принято без замечаний вторая партия" seed={{ added: [' вторая партия'], msg: 'Добавлено в примечание: вторая партия' }} />),
  screen('field-mic-note-long', () => <Note text="Принято без замечаний" max={25} seed={{ msg: 'Не добавлено: примечание стало бы длиннее 25 символов.' }} />),
]
