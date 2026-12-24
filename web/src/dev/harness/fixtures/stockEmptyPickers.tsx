/** Harness fixture of the stock document form whose pickers have nothing to choose (REQ-959): a picker whose
 *  list is empty says what is missing, why the document needs it and links to the screen that creates the record.
 *  The screen is shot with the harness state `empty`; the access state holds the three write atoms, so the links
 *  are drawn. Invented data only; reuses the routes of the sibling stock document fixtures. */
import { AuthContext } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import DocumentNewPage from '@/modules/stock/documents/DocumentNewPage'
import type { HarnessScreen } from '../types'
import { ACCESS, AUTH, routes } from './stockDocuments'

/** A person who may create every record the three pickers ask for: the link to that screen is drawn. */
const WITH_WRITERS = {
  ...ACCESS,
  info: {
    ...ACCESS.info,
    permissions: [...ACCESS.info.permissions, 'OrgStructureWrite', 'LocationsWrite', 'OrgEmployeesWrite'],
  },
}

export const stockEmptyPickersScreens: HarnessScreen[] = [
  {
    name: 'stock-document-new-empty-pickers',
    routes,
    initialPath: '/?kind=receipt',
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={WITH_WRITERS}>
          <div className="lf-main">
            <main className="lf-content">
              <DocumentNewPage />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
  {
    name: 'stock-document-new-empty-pickers-two-sides',
    routes,
    initialPath: '/?kind=transfer',
    render: () => (
      <AuthContext.Provider value={AUTH}>
        <AccessStateProvider state={WITH_WRITERS}>
          <div className="lf-main">
            <main className="lf-content">
              <DocumentNewPage />
            </main>
          </div>
        </AccessStateProvider>
      </AuthContext.Provider>
    ),
  },
]
