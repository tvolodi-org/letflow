/** Harness screens of the page type of the shell (T-5100, design rule 16 of the platform design system).
 *
 *  These screens mount the REAL AppShell, so a capture shows the content column the shell computes:
 *  `page-type-data` declares `data` (the column that fills the window), `page-type-form` declares `form`
 *  (the capped column of one record) and `page-type-reading` declares `reading` (the measure column of
 *  long text). No product screen declares a type yet - parts 2 and 3 of the work do that - so the
 *  declaration lives in the harness only.
 *
 *  NOTE: the harness URL is /__harness/<name>, so the path list of AppShell that decided the width of an
 *  undeclared page is gone (T-5103: `data` is the default of the shell) - the same reason
 *  docsShellT2020.tsx passes the `fluid` prop. The declaration is how these screens pick the other two
 *  columns; the default is unit-tested (AppShell.fluid.test.tsx).
 *  Invented data only. */
import { lazy, Suspense, type ReactElement } from 'react'
import { Route, Routes } from 'react-router-dom'
import { AuthContext } from '@/auth/AuthContext'
import { AccessStateProvider } from '@/auth/access/AccessContext'
import { accessState } from '@/auth/access/fixtures'
import { BrandingProvider } from '@/theming/BrandingProvider'
import { LayoutPrefsProvider } from '@/hooks/useLayoutPrefs'
import { PageHeader } from '@/components/ui/PageHeader'
import { PageTypeDeclaration, type PageType } from '@/components/layout/pageType'
import { useUiLocale } from '@/i18n/uiLocaleStore'
import { AUTH, makeRoutes } from './layoutBase'
import type { FixtureRoute, HarnessScreen } from '../types'

// Lazy: the real shell pulls the OIDC manager, which reads `window` at import; the harness registry is also
// imported in node-environment tests (harness.build.test.ts).
const AppShell = lazy(() => import('@/components/layout/AppShell').then((m) => ({ default: m.AppShell })))

const TXT = {
  en: {
    eyebrow: 'Stock',
    title: 'Movements',
    lede: 'Every movement of the warehouse, in the order it happened.',
    code: 'Code',
    item: 'Item',
    lot: 'Lot',
    qty: 'Quantity',
    value: 'Value',
    warehouse: 'Warehouse',
    when: 'When',
    status: 'Status',
    posted: 'Posted',
    helpEyebrow: 'Help',
    helpTitle: 'How a movement is counted',
    helpLede: 'The rules a counting follows, in the order the screen asks them.',
    p1: 'A movement is counted against the lot it names. The quantity of the line is the quantity that left the warehouse, not the quantity that was written on the document.',
    p2: 'The value of the line is the value of the lot at the moment of the movement. A later price of the item does not change a movement that is already posted.',
    p3: 'A movement that is refused keeps its reason on the line. The reason is shown on the screen of the document, not here, so the count of the warehouse stays the number of the movements that passed.',
  },
  ru: {
    eyebrow: 'Склад',
    title: 'Движения',
    lede: 'Все движения склада в том порядке, в котором они были.',
    code: 'Код',
    item: 'Номенклатура',
    lot: 'Партия',
    qty: 'Количество',
    value: 'Сумма',
    warehouse: 'Склад',
    when: 'Когда',
    status: 'Статус',
    posted: 'Проведено',
    helpEyebrow: 'Справка',
    helpTitle: 'Как считается движение',
    helpLede: 'Правила подсчёта, в том порядке, в котором их спрашивает экран.',
    p1: 'Движение считается по названной в нём партии. Количество строки — это количество, ушедшее со склада, а не количество, написанное в документе.',
    p2: 'Сумма строки — это сумма партии на момент движения. Более поздняя цена номенклатуры не меняет уже проведённое движение.',
    p3: 'Отклонённое движение сохраняет причину в строке. Причина показывается на экране документа, а не здесь, поэтому количество склада остаётся числом движений, которые прошли.',
  },
  kk: {
    eyebrow: 'Қойма',
    title: 'Қозғалыстар',
    lede: 'Қоймадағы барлық қозғалыстар, олар болған ретімен.',
    code: 'Код',
    item: 'Тауар',
    lot: 'Партия',
    qty: 'Саны',
    value: 'Сомасы',
    warehouse: 'Қойма',
    when: 'Қашан',
    status: 'Күйі',
    posted: 'Есептелді',
    helpEyebrow: 'Анықтама',
    helpTitle: 'Қозғалыс қалай есептеледі',
    helpLede: 'Есептеу ережелері, экран сұраған ретімен.',
    p1: 'Қозғалыс өзінде аталған партия бойынша есептеледі. Жолдағы сан — қоймадан шыққан сан, құжатта жазылған сан емес.',
    p2: 'Жолдағы сома — қозғалыс кезіндегі партия сомасы. Тауардың кейінгі бағасы есептелген қозғалысты өзгертпейді.',
    p3: 'Қабылданбаған қозғалыс себебін жолда сақтайды. Себеб құжат экранында көрінеді, мұнда емес, сондықтан қойма саны өткен қозғалыстар саны болып қалады.',
  },
}

const ROWS = [
  ['TR-2026-0041', 'Laptop 14 inch, aluminium case', 'LOT-2026-001', '12.000', '5 400 000.00', 'Almaty central', '23 Dec 2026, 09:14'],
  ['TR-2026-0042', 'Safety helmet', '—', '250.000', '875 000.00', 'Almaty central', '23 Dec 2026, 09:41'],
  ['TR-2026-0043', 'Cable 3 m, shielded, black', 'LOT-2026-014', '1 200.000', '360 000.00', 'Astana hub', '23 Dec 2026, 10:02'],
  ['TR-2026-0044', 'Barcode scanner, wireless', 'LOT-2026-021', '18.000', '1 458 000.00', 'Astana hub', '23 Dec 2026, 10:35'],
]

/** The table of a data screen: it fills the column of the shell, so the width of the column is visible. */
function Table({ t }: { t: (typeof TXT)['en'] }) {
  return (
    <div className="lf-table-wrap">
      <table className="lf-table">
        <thead>
          <tr>
            <th>{t.code}</th>
            <th>{t.item}</th>
            <th>{t.lot}</th>
            <th className="is-num">{t.qty}</th>
            <th className="is-num">{t.value}</th>
            <th>{t.warehouse}</th>
            <th>{t.when}</th>
            <th>{t.status}</th>
          </tr>
        </thead>
        <tbody>
          {ROWS.map((r) => (
            <tr key={r[0]}>
              <td className="mono">{r[0]}</td>
              <td>{r[1]}</td>
              <td className="mono">{r[2]}</td>
              <td className="is-num">{r[3]}</td>
              <td className="is-num">{r[4]}</td>
              <td>{r[5]}</td>
              <td className="mono">{r[6]}</td>
              <td>{t.posted}</td>
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  )
}

/** The content of a data screen: a header and the table of the movements. */
function DataContent() {
  const t = TXT[useUiLocale()]
  return (
    <>
      <PageHeader eyebrow={t.eyebrow} title={t.title} lede={t.lede} />
      <Table t={t} />
    </>
  )
}

/** The content of a form screen: a header and the fields of one record (the narrow column of the shell). */
function FormContent() {
  const t = TXT[useUiLocale()]
  return (
    <>
      <PageHeader eyebrow={t.eyebrow} title={t.title} lede={t.lede} />
      <div className="lf-card">
        <div className="lf-card__body">
          <dl className="lf-dl">
            <dt>{t.code}</dt>
            <dd className="mono">TR-2026-0041</dd>
            <dt>{t.item}</dt>
            <dd>Laptop 14 inch, aluminium case</dd>
            <dt>{t.lot}</dt>
            <dd className="mono">LOT-2026-001</dd>
            <dt>{t.qty}</dt>
            <dd className="mono">12.000</dd>
            <dt>{t.warehouse}</dt>
            <dd>Almaty central</dd>
          </dl>
        </div>
      </div>
    </>
  )
}

/** The content of a reading screen: a header and the paragraphs of a help topic (the measure column). */
function ReadingContent() {
  const t = TXT[useUiLocale()]
  return (
    <>
      <PageHeader eyebrow={t.helpEyebrow} title={t.helpTitle} lede={t.helpLede} />
      <p>{t.p1}</p>
      <p>{t.p2}</p>
      <p>{t.p3}</p>
    </>
  )
}

/** The real shell around a page that declares its type. */
function inShell(type: PageType, content: ReactElement): ReactElement {
  return (
    <AuthContext.Provider value={AUTH}>
      <BrandingProvider>
        <AccessStateProvider state={accessState('tenantAdmin')}>
          <LayoutPrefsProvider>
            <Suspense fallback={null}>
              <Routes>
                <Route element={<AppShell />}>
                  <Route
                    path="*"
                    element={
                      <>
                        <PageTypeDeclaration type={type} />
                        {content}
                      </>
                    }
                  />
                </Route>
              </Routes>
            </Suspense>
          </LayoutPrefsProvider>
        </AccessStateProvider>
      </BrandingProvider>
    </AuthContext.Provider>
  )
}

const notifications: FixtureRoute = {
  match: (path, method) => path === '/api/v1/me/notifications' && method === 'GET',
  reply: () => ({ status: 200, body: { notifications: [], unread_count: 0 } }),
}

const routes: FixtureRoute[] = [...makeRoutes(null), notifications]

export const pageTypeColumnScreens: HarnessScreen[] = [
  {
    name: 'page-type-data',
    routes,
    initialPath: '/admin/stock/movements',
    render: () => inShell('data', <DataContent />),
  },
  {
    name: 'page-type-form',
    routes,
    initialPath: '/admin/stock/movements/TR-2026-0041',
    render: () => inShell('form', <FormContent />),
  },
  {
    name: 'page-type-reading',
    routes,
    initialPath: '/help/stock-movements',
    render: () => inShell('reading', <ReadingContent />),
  },
]
