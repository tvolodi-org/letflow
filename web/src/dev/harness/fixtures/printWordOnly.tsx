/** Harness screens of the Word only state of a print menu (T-5368): the PDF was refused because the company
 *  has its own template, so the line and the Word save stand at the button. No request leaves the browser. */
import type { ReactElement } from 'react'
import { IntlProvider } from 'react-intl'
import { AssetsIntlProvider } from '@/modules/assets/AssetsIntlProvider'
import { AssetFormMenu } from '@/modules/assets/documents/AssetFormMenu'
import { HrIntlProvider } from '@/modules/hr/hrMessages'
import { HrPrintMenu } from '@/modules/hr/HrPrintMenu'
import { OfficialFormMenu } from '@/modules/stock/forms/OfficialFormMenu'
import { StockIntlProvider } from '@/modules/stock/StockIntlProvider'
import type { HarnessScreen } from '../types'

const offer = { save: () => undefined }

function page(menu: ReactElement): ReactElement {
  return (
    <IntlProvider locale="en" messages={{}}>
      <div className="lf-main">
        <main className="lf-content lf-content--fluid">{menu}</main>
      </div>
    </IntlProvider>
  )
}

export const printWordOnlyScreens: HarnessScreen[] = [
  {
    name: 'stock-form-menu-word-only',
    routes: [],
    render: () =>
      page(
        <StockIntlProvider>
          <OfficialFormMenu forms={['z2']} busyKey={null} onPick={() => undefined} wordOnly={offer} />
        </StockIntlProvider>,
      ),
  },
  {
    name: 'asset-form-menu-word-only',
    routes: [],
    render: () =>
      page(
        <AssetsIntlProvider>
          <AssetFormMenu forms={['da1']} busyKey={null} onPick={() => undefined} wordOnly={offer} />
        </AssetsIntlProvider>,
      ),
  },
  {
    name: 'hr-print-menu-word-only',
    routes: [],
    render: () =>
      page(
        <HrIntlProvider>
          <HrPrintMenu label="PDF / Word" testId="hr-print" groups={[{ id: 'order' }]} busy={false} onPick={() => undefined} wordOnly={offer} />
        </HrIntlProvider>,
      ),
  },
]
