/** Module independence, slice 6 (T-4676, docs/bp/platform-module-independence.md section 5): the menu words, the
 *  permission words and the print forms of a module come from the module's folder. The proof is a fixture module:
 *  it takes the place of one registered module, declares these things in its definition, and they appear in the
 *  menu catalogue, on the groups page catalogue and on the Official forms screen with no edit of a core file. */
import { describe, expect, it, vi } from 'vitest'
import { navLabel, navMessages } from '@/components/layout/navMessages'
import { roleGrantPermissionLabels, roleGrantPermissionNotes } from '@/pages/admin/roleGrantMessages'
import { officialFormsMessages } from '@/pages/admin/official-forms/officialFormsMessages'
import { OFFICIAL_TEMPLATE_FORMS, usesCompanyTemplate } from '@/pages/admin/official-forms/officialFormsModel'

vi.mock('@/modules/procurement/index', () => {
  const w = (word: string) => ({ en: `${word} en`, ru: `${word} ru`, kk: `${word} kk` })
  const by = (key: string, word: string) => ({
    en: { [key]: `${word} en` },
    ru: { [key]: `${word} ru` },
    kk: { [key]: `${word} kk` },
  })
  return {
    procurementModuleDefinition: {
      id: 'fixture_mod',
      routeObjects: [],
      navItems: [{ to: '/admin/fixture-things', label: 'Fixture things', permission: 'FixtureRead' }],
      navLabels: by('/admin/fixture-things', 'menu'),
      permissionLabels: by('FixtureRead', 'permission'),
      permissionNotes: by('FixtureRead', 'note'),
      printForms: {
        order: 25,
        label: w('group'),
        forms: [
          { id: 'fx1', code: w('code'), name: w('name') },
          { id: 'fx2', code: w('code2'), name: w('name2'), platformRendered: true },
        ],
      },
    },
  }
})

const LOCALES = ['en', 'ru', 'kk'] as const

describe('a module declares its own menu words, permission words and print forms', () => {
  it.each(LOCALES)('menu word of the fixture module in %s', (l) => {
    expect(navLabel(l, '/admin/fixture-things', 'Fixture things')).toBe(`menu ${l}`)
  })

  it.each(LOCALES)('permission name and note of the fixture module in %s', (l) => {
    expect(roleGrantPermissionLabels[l].FixtureRead).toBe(`permission ${l}`)
    expect(roleGrantPermissionNotes[l].FixtureRead).toBe(`note ${l}`)
  })

  it.each(LOCALES)('print-form words of the fixture module in %s', (l) => {
    expect(officialFormsMessages[l]['officialForms.module.fixture_mod']).toBe(`group ${l}`)
    expect(officialFormsMessages[l]['officialForms.form.fx1.code']).toBe(`code ${l}`)
    expect(officialFormsMessages[l]['officialForms.form.fx1.name']).toBe(`name ${l}`)
  })

  it('its forms are listed as one group, at the place its order gives', () => {
    expect([...new Set(OFFICIAL_TEMPLATE_FORMS.map((f) => f.module))]).toEqual(['assets', 'stock', 'fixture_mod', 'hr'])
    expect(OFFICIAL_TEMPLATE_FORMS.filter((f) => f.module === 'fixture_mod').map((f) => f.id)).toEqual(['fx1', 'fx2'])
  })

  it('a platform-rendered form is the flag of the form', () => {
    expect(usesCompanyTemplate('fx1')).toBe(true)
    expect(usesCompanyTemplate('fx2')).toBe(false)
  })

  it('the core words and the words of the other modules are still there', () => {
    expect(navMessages.ru.items['/tasks']).toBe('Мои задачи')
    expect(navMessages.ru.items['/admin/hr/orders']).toBe('Приказы')
    expect(roleGrantPermissionLabels.en.AssetsPost).toBe('Post asset documents')
    expect(officialFormsMessages.kk['officialForms.module.stock']).toBe('Қорлар')
  })
})
