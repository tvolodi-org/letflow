/**
 * T-4527: the English eyebrow of the nine admin pages reads 'Company administration'.
 *
 * T-4512 renamed the English side-bar group of the company's own tools and left the page
 * eyebrows out as a separate decision, so the nine admin pages still read 'Tenant
 * administration' above their title in English. The owner reads the old wording as the
 * administration of every tenant, so the page eyebrows follow the group label.
 *
 * Every page renders its eyebrow from the message catalogue (`PageHeader eyebrow={t('<key>.eyebrow')}`),
 * so the English value of that key is what the user reads above the title. The Russian and
 * the Kazakh wording are NOT part of this task (they already read the right thing), so they
 * are pinned here as well: the rename touched the English text only.
 *
 * The ninth page (Process metrics) keeps its messages inside the page module, so its
 * eyebrow is pinned by the render in `web/src/pages/admin/__tests__/ProcessMetricsPage.test.tsx`.
 */
import { describe, expect, it } from 'vitest'

import { importMessages } from '@/i18n/importMessages'
import { approvalRoutesMessages } from '@/pages/admin/approval-routes/approvalRoutesMessages'
import { approvalRulesMessages } from '@/pages/admin/approval-rules/approvalRulesMessages'
import { ledgerSettingsMessages } from '@/pages/admin/ledger-settings/ledgerSettingsMessages'
import { numberSequencesMessages } from '@/pages/admin/number-sequences/numberSequencesMessages'
import { officialFormsMessages } from '@/pages/admin/official-forms/officialFormsMessages'
import { usersImportMessages } from '@/pages/admin/usersImport/usersImportMessages'
import { scheduledJobsMessages } from '@/pages/scheduledJobs/scheduledJobsMessages'

type Catalog = Record<'en' | 'ru' | 'kk', Record<string, string>>

interface Page {
  /** The screen the user reads the eyebrow on. */
  screen: string
  catalog: Catalog
  key: string
  en: string
  ru: string
  kk: string
}

const PAGES: Page[] = [
  {
    screen: 'Master data import',
    catalog: importMessages,
    key: 'import.eyebrow',
    en: 'Company administration · Import',
    ru: 'Администрирование · Импорт',
    kk: 'Компания әкімшілігі · Импорт',
  },
  {
    screen: 'Approval routes',
    catalog: approvalRoutesMessages,
    key: 'approvalRoutes.eyebrow',
    en: 'Company administration',
    ru: 'Администрирование организации',
    kk: 'Ұйымды әкімшілендіру',
  },
  {
    screen: 'Approval rules',
    catalog: approvalRulesMessages,
    key: 'approvalRules.eyebrow',
    en: 'Company administration',
    ru: 'Администрирование организации',
    kk: 'Ұйымды әкімшілендіру',
  },
  {
    screen: 'Negative balances (ledger settings)',
    catalog: ledgerSettingsMessages,
    key: 'ledgerSettings.eyebrow',
    en: 'Company administration',
    ru: 'Администрирование организации',
    kk: 'Ұйымды әкімшілендіру',
  },
  {
    screen: 'Number sequences',
    catalog: numberSequencesMessages,
    key: 'numberSequences.eyebrow',
    en: 'Company administration',
    ru: 'Администрирование организации',
    kk: 'Ұйымды әкімшілендіру',
  },
  {
    screen: 'Official forms',
    catalog: officialFormsMessages,
    key: 'officialForms.eyebrow',
    en: 'Company administration',
    ru: 'Администрирование организации',
    kk: 'Ұйымды әкімшілендіру',
  },
  {
    screen: 'Import users',
    catalog: usersImportMessages,
    key: 'usersImport.eyebrow',
    en: 'Company administration · Users',
    ru: 'Администрирование · Пользователи',
    kk: 'Компания әкімшілігі · Пайдаланушылар',
  },
  {
    screen: 'Scheduled jobs',
    catalog: scheduledJobsMessages,
    key: 'scheduledJobs.eyebrow',
    en: 'Company administration',
    ru: 'Администрирование организации',
    kk: 'Ұйымды әкімшілендіру',
  },
]

describe('T-4527 the English eyebrow of the admin pages reads Company administration', () => {
  it('covers eight of the nine admin pages (the ninth is pinned by its own page test)', () => {
    expect(PAGES).toHaveLength(8)
  })

  for (const page of PAGES) {
    it(`${page.screen} reads '${page.en}' above its title in English`, () => {
      expect(page.catalog.en[page.key]).toBe(page.en)
    })

    it(`${page.screen} keeps its Russian and its Kazakh wording`, () => {
      expect(page.catalog.ru[page.key]).toBe(page.ru)
      expect(page.catalog.kk[page.key]).toBe(page.kk)
    })
  }

  it('no admin page keeps the old English wording', () => {
    const old = PAGES.filter((page) => page.catalog.en[page.key].includes('Tenant administration'))
    expect(old.map((page) => page.screen)).toEqual([])
  })
})
