/** ProcessBindingStrip — process binding B8 (T-4881): the strip above the actions of a module screen, shown only to the
 *  holder of ProcessBindingsManage when the tenant runs its own copy of one of the module's processes. */
import React from 'react'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { P, useAccess } from '@/auth/access'
import { useToast } from '@/hooks/useToast'
import { useDefinition } from '@/hooks/useDefinitions'
import { useProcessBindingsList, useStandardProcess, useUnbindProcess } from '@/hooks/useProcessBindings'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { bindErrorText, fill, processBindingsMessages } from './processBindingsMessages'

/** `keyPrefix`: the module's fixed process names start with it (`stock_`, `assets_`, `maintenance_`). */
export function ProcessBindingStrip({ keyPrefix }: { keyPrefix: string }): React.ReactElement | null {
  const access = useAccess()
  const allowed = access.can(P.ProcessBindingsManage)
  const list = useProcessBindingsList(allowed)
  if (!allowed) return null
  const bound = (list.data?.items ?? []).filter((b) => b.standard_key.startsWith(keyPrefix))
  if (bound.length === 0) return null
  return (
    <div data-testid="process-binding-strip">
      {bound.map((b) => (
        <StripRow key={b.standard_key} standardKey={b.standard_key} definitionId={b.definition_id} basedOnVersion={b.based_on_version} />
      ))}
    </div>
  )
}

function StripRow(props: { standardKey: string; definitionId: string; basedOnVersion: number }) {
  const m = processBindingsMessages[useUiLocale()]
  const toast = useToast()
  const copy = useDefinition(props.definitionId)
  const standard = useStandardProcess(props.standardKey)
  const unbind = useUnbindProcess()
  const current = Number.parseInt(standard.data?.version ?? '', 10)
  const stale = Number.isFinite(current) && current > props.basedOnVersion
  return (
    <Banner
      tone={stale ? 'warning' : 'info'}
      title={fill(m.stripTitle, { name: copy.data?.name ?? '' })}
      action={
        <Button
          variant="secondary"
          size="sm"
          data-testid={`process-binding-back-${props.standardKey}`}
          loading={unbind.isPending}
          onClick={() => unbind.mutate(props.standardKey, { onSuccess: () => toast.success(m.wentBack) })}
        >
          {unbind.isPending ? m.goingBack : m.goBack}
        </Button>
      }
    >
      {fill(m.stripBasedOn, { key: props.standardKey, version: props.basedOnVersion })}
      {stale ? ` ${fill(m.stale, { version: current })}` : ''}
      {unbind.isError ? ` ${bindErrorText(unbind.error, m)}` : ''}
    </Banner>
  )
}
