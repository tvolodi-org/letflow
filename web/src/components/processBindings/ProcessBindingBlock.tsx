/** ProcessBindingBlock — process binding B8 (T-4881), design docs/bp/tenant-process-binding.md section 6.
 *  Shown on the definition screen of a copy ("<standard>-copy") to the holder of ProcessBindingsManage:
 *  "the standard / this copy", a reason and Save (PUT), or the way back (DELETE). The copy header names its source. */
import React, { useState } from 'react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Select } from '@/components/ui/Select'
import { useToast } from '@/hooks/useToast'
import { useBindProcess, useProcessBindingsList, useStandardProcess, useUnbindProcess } from '@/hooks/useProcessBindings'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import type { ProcessDefinition } from '@/types/api'
import { bindErrorText, fill, processBindingsMessages, standardKeyOfCopy } from './processBindingsMessages'

export function ProcessBindingBlock({ def }: { def: ProcessDefinition }): React.ReactElement | null {
  const key = standardKeyOfCopy(def.name)
  if (key === null) return null
  return <BlockFor def={def} standardKey={key} />
}

function BlockFor({ def, standardKey }: { def: ProcessDefinition; standardKey: string }) {
  const m = processBindingsMessages[useUiLocale()]
  const toast = useToast()
  const list = useProcessBindingsList()
  const standard = useStandardProcess(standardKey)
  const bind = useBindProcess()
  const unbind = useUnbindProcess()
  const bound = list.data?.items.find((b) => b.standard_key === standardKey) ?? null
  const boundHere = bound !== null && bound.definition_id === def.id
  const [choice, setChoice] = useState<'standard' | 'copy' | null>(null)
  const [reason, setReason] = useState('')
  const value = choice ?? (boundHere ? 'copy' : 'standard')
  const active = def.status === 'ACTIVE'
  const standardVersion = Number.parseInt(standard.data?.version ?? '1', 10) || 1
  const err = bind.isError ? bindErrorText(bind.error, m) : unbind.isError ? bindErrorText(unbind.error, m) : null

  const save = () => {
    if (value === 'copy') {
      bind.mutate(
        { standardKey, body: { definition_id: def.id, reason: reason.trim(), based_on_version: standardVersion } },
        { onSuccess: () => { setChoice(null); setReason(''); toast.success(m.saved) } },
      )
    } else if (boundHere) {
      unbind.mutate(standardKey, { onSuccess: () => { setChoice(null); toast.success(m.wentBack) } })
    }
  }
  const pending = bind.isPending || unbind.isPending
  const canSave = !pending && (value === 'copy' ? active && reason.trim() !== '' : boundHere)

  return (
    <section className="lf-card" data-testid="process-binding-block" aria-label={m.blockTitle}>
      <div className="lf-card__body lf-pbind">
        <h3>{m.blockTitle}</h3>
        <p className="lf-hint">{fill(m.blockLede, { key: standardKey })}</p>
        <p className="mono caption" data-testid="process-binding-based-on">
          {fill(m.basedOn, { key: standardKey, version: standard.data?.version ?? '' })}
        </p>
        {list.isError && (
          <Banner tone="danger" action={<Button variant="secondary" size="sm" onClick={() => void list.refetch()}>{m.retry}</Button>}>
            {m.loadFailed}
          </Banner>
        )}
        {!active && <Banner tone="warning">{m.needsActive}</Banner>}
        <Select
          label={m.blockTitle}
          hideLabel
          width="m"
          value={value}
          onChange={(v) => setChoice(v === 'copy' ? 'copy' : 'standard')}
          options={[{ value: 'standard', label: m.useStandard }, { value: 'copy', label: m.useCopy, disabled: !active }]}
        />
        {value === 'copy' && (
          <label className="lf-field">
            <span className="lf-label">{m.reasonLabel}</span>
            <textarea
              className="lf-control"
              data-testid="process-binding-reason"
              value={reason}
              rows={2}
              maxLength={500}
              onChange={(e) => setReason(e.target.value)}
              aria-describedby="process-binding-reason-hint"
            />
            <span id="process-binding-reason-hint" className="lf-hint">{m.reasonHint}</span>
          </label>
        )}
        {err !== null && <Banner tone="danger">{err}</Banner>}
        <Button variant="primary" size="sm" data-testid="process-binding-save" onClick={save} disabled={!canSave} loading={pending}>
          {pending ? m.saving : m.save}
        </Button>
      </div>
    </section>
  )
}
