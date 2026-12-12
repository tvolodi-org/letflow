/** ModuleUninstallPage — REQ-630 (decision 0066 D8 slice 5): uninstall and reactivate a tenant module.
 *
 *  Two sections, each with its own mutation and message area. Uninstalled modules
 *  are not listed (no route lists them), so reactivation takes a typed module id.
 *  Error text comes from describeModuleTransitionError only; every 404 reads the same.
 */
import React, { useState } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { PageLayout } from '@/components/ui/PageLayout'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { DataTable } from '@/components/ui/DataTable'
import { StatusPill } from '@/components/ui/StatusPill'
import { ConfirmDialog } from '@/components/ui/ConfirmDialog'
import { useInstalledModules } from '@/hooks/useInstalledModules'
import { useToast } from '@/hooks/useToast'
import { useTenantScopedQueryKeys } from '@/api/useTenantScopedQueryKeys'
import { tenantModulesApi, type TenantModuleTransitionResult } from '@/api/tenantModules'
import { isModulesUninstallEnabled } from '@/config/modulesUninstallFlag'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { INSTALLABLE_MODULES, moduleLifecycleMessages, type InstallableModule } from './moduleInstallInfo'
import { describeInstallError } from './installErrors'
import { describeModuleTransitionError, type ModuleTransitionError } from './moduleLifecycleErrors'

const th: React.CSSProperties = { textAlign: 'left', padding: '.5rem .75rem', borderBottom: '2px solid var(--border-default)' }
const td: React.CSSProperties = { padding: '.5rem .75rem', borderBottom: '1px solid var(--border-default)' }

function ErrorView({ error }: { error: ModuleTransitionError }): React.ReactElement {
  if (error.kind === 'open_work') {
    return (
      <div role="alert">
        <p>This module still has running work and cannot be uninstalled.</p>
        <p>Open instances: {error.openInstances}</p>
        <p>Open tasks: {error.openTasks}</p>
        <p>Finish or cancel the work and try again.</p>
      </div>
    )
  }
  if (error.kind === 'dependents') {
    return (
      <div role="alert">
        <p>Other installed modules depend on this one:</p>
        <ul>
          {error.dependents.map((d) => (
            <li key={d}>{d}</li>
          ))}
        </ul>
      </div>
    )
  }
  return <div role="alert">{error.text}</div>
}

/** `initialInstall` opens the install dialog of that module at once (the harness shows the dialog with it). */
export default function ModuleUninstallPage({ initialInstall }: { initialInstall?: string } = {}): React.ReactElement {
  const qc = useQueryClient()
  const tenantKeys = useTenantScopedQueryKeys()
  const toast = useToast()
  const modulesQuery = useInstalledModules()
  const modules = modulesQuery.data ?? []

  const [rationale, setRationale] = useState('')
  const [pending, setPending] = useState<string | null>(null)
  const [uninstallError, setUninstallError] = useState<ModuleTransitionError | null>(null)
  const [uninstallDone, setUninstallDone] = useState<string | null>(null)

  const [reactivateId, setReactivateId] = useState('')
  const [reactivateRationale, setReactivateRationale] = useState('')
  const [reactivateError, setReactivateError] = useState<ModuleTransitionError | null>(null)
  const [reactivateDone, setReactivateDone] = useState<string | null>(null)

  // T-4490: the flag hides only the uninstall and reactivate halves; install is always there.
  const lifecycleEnabled = isModulesUninstallEnabled()
  const locale = useUiLocale()
  const t = moduleLifecycleMessages[locale]
  const installedIds = new Set(modules.map((m) => m.module_id))
  const [installPending, setInstallPending] = useState<string | null>(initialInstall ?? null)
  const [installReason, setInstallReason] = useState('')
  const [installError, setInstallError] = useState<string | null>(null)

  const refreshModules = () => qc.invalidateQueries({ queryKey: tenantKeys.me.modules() })
  const doneText = (r: TenantModuleTransitionResult) => `Module ${r.module_id} is now ${r.status}.`

  const uninstallMutation = useMutation({
    mutationFn: (v: { id: string; rationale: string }) => tenantModulesApi.uninstall(v.id, v.rationale),
    onSuccess: (r) => {
      setUninstallError(null)
      setUninstallDone(doneText(r))
      setRationale('')
      void refreshModules()
    },
    onError: (err) => {
      setUninstallDone(null)
      setUninstallError(describeModuleTransitionError(err))
    },
    onSettled: () => setPending(null),
  })

  const reactivateMutation = useMutation({
    mutationFn: (v: { id: string; rationale: string }) => tenantModulesApi.reactivate(v.id, v.rationale),
    onSuccess: (r) => {
      setReactivateError(null)
      setReactivateDone(doneText(r))
      setReactivateId('')
      setReactivateRationale('')
      void refreshModules()
    },
    onError: (err) => {
      setReactivateDone(null)
      setReactivateError(describeModuleTransitionError(err))
    },
  })

  const installMutation = useMutation({
    mutationFn: (v: { id: string; rationale: string }) => tenantModulesApi.install(v.id, v.rationale),
    onSuccess: (_r, v) => {
      setInstallError(null)
      // T-4505: the result is a notification (the toast the product uses elsewhere), and the list
      // refreshes, so the module shows as Installed.
      toast.success(t.done(v.id))
      setInstallPending(null)
      void refreshModules()
    },
    onError: (err, v) => {
      setInstallError(describeInstallError(err, v.id, installedIds, locale, t.moduleName))
      // Already installed: the list is stale, refresh it.
      if ((err as { status?: unknown } | null)?.status === 409) void refreshModules()
    },
  })

  const installBody = (id: string | null) => {
    const m = INSTALLABLE_MODULES.find((x) => x.id === id)
    if (!m) return ''
    const deps = m.dependsOn.length ? `${t.needsModules} ${m.dependsOn.map((d) => t.moduleName[d] ?? d).join(', ')}. ` : ''
    const perms = m.permissions.length ? `${t.needsPermissions} ${t.access[m.id] ?? ''}. ` : ''
    return `${deps}${perms}${t.rolesNote}`
  }

  const confirmInstall = () => {
    if (installPending === null || installMutation.isPending) return
    setInstallError(null)
    installMutation.mutate({ id: installPending, rationale: installReason.trim() || t.rationaleDefault })
  }

  const rationaleBlank = rationale.trim() === ''
  const reactivateBlank = reactivateId.trim() === '' || reactivateRationale.trim() === ''

  const confirmUninstall = () => {
    if (pending === null || uninstallMutation.isPending) return
    setUninstallError(null)
    setUninstallDone(null)
    uninstallMutation.mutate({ id: pending, rationale: rationale.trim() })
  }

  const submitReactivate = () => {
    if (reactivateBlank || reactivateMutation.isPending) return
    setReactivateError(null)
    setReactivateDone(null)
    reactivateMutation.mutate({ id: reactivateId.trim(), rationale: reactivateRationale.trim() })
  }

  return (
    <PageLayout title={t.pageTitle}>
      <div style={{ display: 'flex', flexDirection: 'column', gap: '2rem' }}>
        <section aria-labelledby="install-modules-heading" data-testid="install-modules">
          <h2 id="install-modules-heading">{t.installHeading}</h2>
          <p>{t.installLede}</p>
          <p>{t.rolesNote}</p>
          <Field label={t.rationale} width="l">
            <textarea
              data-testid="install-rationale"
              value={installReason}
              onChange={(e) => setInstallReason(e.target.value)}
              rows={2}
              placeholder={t.rationaleDefault}
            />
          </Field>
          <div data-testid="installable-modules-table">
            <DataTable<InstallableModule>
              isLoading={modulesQuery.isLoading}
              emptyMessage={t.loading}
              data={[...INSTALLABLE_MODULES]}
              getRowId={(m) => m.id}
              columns={[
                { id: 'order', header: t.order, mono: true, render: (m) => INSTALLABLE_MODULES.indexOf(m) + 1 },
                { id: 'module', header: t.moduleCol, render: (m) => (<><strong>{t.moduleName[m.id] ?? m.id}</strong> <code>{m.id}</code></>) },
                { id: 'needs', header: t.needsModules, render: (m) => m.dependsOn.map((d) => t.moduleName[d] ?? d).join(', ') || '—' },
                { id: 'access', header: t.needsPermissions, render: (m) => t.access[m.id] ?? '—' },
                {
                  id: 'action',
                  header: t.install,
                  hideStackLabel: true,
                  render: (m) =>
                    installedIds.has(m.id) ? (
                      <span data-testid={`installed-${m.id}`}>
                        <StatusPill tone="success" glyph="dot">{t.installed}</StatusPill>
                      </span>
                    ) : (
                      <Button variant="primary" size="sm" disabled={installMutation.isPending} onClick={() => { setInstallError(null); setInstallPending(m.id) }} data-testid={`install-${m.id}`}>
                        {t.install}
                      </Button>
                    ),
                },
              ]}
            />
          </div>
        </section>

        {lifecycleEnabled && (
          <>
        <section aria-labelledby="installed-modules-heading">
          <h2 id="installed-modules-heading">{t.installedHeading}</h2>
          <label style={{ display: 'block', marginBottom: '1rem' }}>
            Rationale (required)
            <br />
            <textarea
              data-testid="uninstall-rationale"
              value={rationale}
              onChange={(e) => setRationale(e.target.value)}
              rows={3}
              style={{ width: '100%' }}
            />
          </label>
          {modulesQuery.isLoading ? (
            <p>Loading installed modules…</p>
          ) : modules.length === 0 ? (
            <p>No installed modules.</p>
          ) : (
            <table data-testid="installed-modules-table" style={{ width: '100%', borderCollapse: 'collapse', fontSize: '.85rem' }}>
              <thead>
                <tr>
                  {[t.moduleCol, 'Version', ''].map((h, i) => (
                    <th key={i} style={th}>
                      {h}
                    </th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {modules.map((m) => (
                  <tr key={m.module_id}>
                    <td style={td}>{m.module_id}</td>
                    <td style={td}>{m.version}</td>
                    <td style={td}>
                      <Button
                        variant="danger"
                        size="sm"
                        disabled={rationaleBlank || uninstallMutation.isPending}
                        onClick={() => setPending(m.module_id)}
                        data-testid={`uninstall-${m.module_id}`}
                      >
                        {t.uninstall}
                      </Button>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          )}
          {uninstallError && <ErrorView error={uninstallError} />}
          {uninstallDone && <div role="status">{uninstallDone}</div>}
        </section>

        <section aria-labelledby="reactivate-heading">
          <h2 id="reactivate-heading">Reactivate</h2>
          <p>Uninstalled modules are not listed. Type the module id to reactivate it.</p>
          <label style={{ display: 'block', marginBottom: '.5rem' }}>
            Module id{' '}
            <input data-testid="reactivate-module-id" value={reactivateId} onChange={(e) => setReactivateId(e.target.value)} />
          </label>
          <label style={{ display: 'block', marginBottom: '1rem' }}>
            Rationale (required)
            <br />
            <textarea
              data-testid="reactivate-rationale"
              value={reactivateRationale}
              onChange={(e) => setReactivateRationale(e.target.value)}
              rows={3}
              style={{ width: '100%' }}
            />
          </label>
          <Button
            variant="primary"
            size="md"
            disabled={reactivateBlank || reactivateMutation.isPending}
            onClick={submitReactivate}
            data-testid="reactivate-submit"
          >
            Reactivate
          </Button>
          {reactivateError && <ErrorView error={reactivateError} />}
          {reactivateDone && <div role="status">{reactivateDone}</div>}
        </section>
          </>
        )}
      </div>

      <ConfirmDialog
        open={installPending !== null}
        title={t.installTitle(installPending ?? '')}
        body={installBody(installPending)}
        confirmText={t.confirm}
        cancelText={t.cancel}
        isLoading={installMutation.isPending}
        error={installError}
        onConfirm={confirmInstall}
        onCancel={() => { setInstallPending(null); setInstallError(null) }}
      />

      <ConfirmDialog
        open={pending !== null}
        title={t.uninstallTitle(pending ?? '')}
        body="Running work blocks the uninstall. Data is kept, and you can reactivate the module later."
        confirmText={t.uninstall}
        confirmVariant="danger"
        isLoading={uninstallMutation.isPending}
        onConfirm={confirmUninstall}
        onCancel={() => setPending(null)}
      />
    </PageLayout>
  )
}
