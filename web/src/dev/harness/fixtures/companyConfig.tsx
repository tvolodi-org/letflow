/** Harness fixture of T-3814: the company logo and configuration-bundle sections. One screen per state:
 *  empty, logo chosen, logo refused (type), bundle chosen, remove-logo confirm, import confirm. */
import { useEffect } from 'react'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { CompanyLogo } from '@/pages/admin/CompanyLogo'
import { CompanyConfigBundle } from '@/pages/admin/CompanyConfigBundle'
import { holdHarnessReady } from '../fixtureFetch'
import type { HarnessScreen } from '../types'

type Step = 'none' | 'logo' | 'logo-bad' | 'bundle' | 'remove' | 'import'

function setFile(host: string, file: File): boolean {
  const input = document.querySelector<HTMLInputElement>(`[data-testid="${host}"] [data-testid="dropzone-input"]`)
  if (!input) return false
  const dt = new DataTransfer()
  dt.items.add(file)
  input.files = dt.files
  input.dispatchEvent(new Event('change', { bubbles: true }))
  return true
}

function clickButton(host: string, testid: string): boolean {
  const btn = document.querySelector<HTMLButtonElement>(`[data-testid="${host}"] [data-testid="${testid}"]`)
  if (!btn || btn.disabled) return false
  btn.click()
  return true
}

/** After mount: drive the sections into the state of the screen, then release the ready signal. */
function Driver({ step }: { step: Step }) {
  useEffect(() => {
    const release = holdHarnessReady()
    const png = new File(['x'], 'logo.png', { type: 'image/png' })
    const gif = new File(['x'], 'logo.gif', { type: 'image/gif' })
    const json = new File(['{"bundle_schema_version":2}'], 'company-configuration.json', { type: 'application/json' })
    let tries = 0
    const timer = window.setInterval(() => {
      tries += 1
      let done = false
      if (step === 'logo') done = setFile('company-logo', png)
      else if (step === 'logo-bad') done = setFile('company-logo', gif)
      else if (step === 'bundle') done = setFile('company-config-bundle', json)
      else if (step === 'remove') done = clickButton('company-logo', 'company-logo-remove')
      else if (step === 'import') {
        if (!document.querySelector('[data-testid="config-bundle-import"]:not([disabled])')) setFile('company-config-bundle', json)
        done = clickButton('company-config-bundle', 'config-bundle-import')
      } else done = true
      if (done || tries > 200) {
        window.clearInterval(timer)
        window.setTimeout(release, 400)
      }
    }, 20)
    return () => {
      window.clearInterval(timer)
      release()
    }
  }, [step])
  return null
}

function page(step: Step) {
  return () => {
    const qc = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    return (
      <QueryClientProvider client={qc}>
        <div style={{ padding: '1.5rem', maxWidth: '640px' }}>
          <CompanyLogo />
          <CompanyConfigBundle />
        </div>
        <Driver step={step} />
      </QueryClientProvider>
    )
  }
}

export const companyConfigScreens: HarnessScreen[] = (
  ['none', 'logo', 'logo-bad', 'bundle', 'remove', 'import'] as Step[]
).map((step) => ({ name: `company-config-${step}`, routes: [], render: page(step) }))
