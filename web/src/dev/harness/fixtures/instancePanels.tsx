/** Harness fixtures of T-5459: the dialogs of the page of a running process, with their words.
 *  Invented data only. The screens show the dialog as it stands when it opens. */
import { CancelInstanceDialog } from '@/components/instances/CancelInstanceDialog'
import { RebindPinDialog } from '@/components/instances/RebindPinDialog'
import type { HarnessScreen } from '../types'

export const instancePanelsScreens: HarnessScreen[] = [
  {
    name: 'instance-panels-cancel-dialog',
    routes: [],
    render: () => (
      <CancelInstanceDialog
        open
        instanceId="inst-5459"
        instanceName="Заявка на закупку"
        onConfirm={() => {}}
        onCancel={() => {}}
        isPending={false}
      />
    ),
  },
  {
    name: 'instance-panels-rebind-dialog',
    routes: [],
    render: () => (
      <RebindPinDialog
        open
        instanceId="inst-5459"
        pin={{ kind: 'catalog_entry', ref: 'service-billing', resolved_id: null, version: '3', source: 'resolved' }}
        onClose={() => {}}
        onSuccess={() => {}}
      />
    ),
  },
]
