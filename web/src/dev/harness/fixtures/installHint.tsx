/** Harness fixtures of the "Install on your phone" guide of the home screen (T-1962, O-003, T-5430): the closed
 *  line and the open guide. It is drawn on phones only (390 px); at a wider width the screen is empty below. */
import { useEffect } from 'react'
import { TopBar } from '@/components/ui/TopBar'
import { InstallHint } from '@/components/layout/InstallHint'
import type { HarnessScreen } from '../types'

function hintScreen(name: string, open: boolean): HarnessScreen {
  function Screen() {
    useEffect(() => {
      if (open) document.querySelector<HTMLButtonElement>('[data-testid="install-hint-open"]')?.click()
    }, [])
    return (
      <div className="lf-main">
        <TopBar />
        <main className="lf-content">
          <h1>Demo company</h1>
          <InstallHint />
        </main>
      </div>
    )
  }
  return { name, routes: [], render: () => <Screen /> }
}

export const installHintScreens: HarnessScreen[] = [hintScreen('install-hint-open', true), hintScreen('install-hint-entry', false)]
