/** ModuleNotInstalledBanner — T-4553. The write of a module screen answered 404 and no record can be gone (a create):
 *  the module is not installed for this company. Stays on the screen and links the Modules screen. */
import { Link } from 'react-router-dom'
import { Banner } from './Banner'
import { useUiMessages } from './uiMessages'

export function ModuleNotInstalledBanner({ module }: { module: string }) {
  const messages = useUiMessages()
  return (
    <Banner tone="danger">
      {messages.moduleNotInstalled.replace('{module}', module)}{' '}
      <Link to="/admin/module-lifecycle">{messages.moduleNotInstalledLink}</Link>
    </Banner>
  )
}
