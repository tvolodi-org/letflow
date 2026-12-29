// @vitest-environment node
/** T-1983 model tests M1-M7: registry vs priv/print_forms, per-form state, refusal codes vs the Elixir source,
 *  places, reason codes, conflict mapping, rollbackable. REQ-944 (T-5163): the current copy of a form and the
 *  state of its standard (M1, M2). */
import { mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { describe, expect, it } from 'vitest'
import type { OfficialFormTemplateMeta } from '@/api/officialFormTemplates'
import { officialFormsMessages } from '../officialFormsMessages'
import {
  OFFICIAL_TEMPLATE_FORMS,
  PLATFORM_RENDERED_FORMS,
  REASON_CODES,
  REFUSAL_CODES,
  conflictKey,
  currentCopy,
  fileNameOf,
  formState,
  isReasonCode,
  knownReasonId,
  placeParts,
  rollbackable,
  rowsOf,
  standardState,
  usesCompanyTemplate,
  isShippedTemplateForm,
} from '../officialFormsModel'

const REPO = join(__dirname, '..', '..', '..', '..', '..', '..')

function row(over: Partial<OfficialFormTemplateMeta>): OfficialFormTemplateMeta {
  return {
    id: 'x', form: 'z1', locale: 'ru', version_no: 1, status: 'retired', byte_size: 1, sha256: '', rollback_of: null,
    created_by: null, activated_by: null, activated_at: null, retired_at: null, reason_code: null,
    inserted_at: '', updated_at: '', standard_version: 'a'.repeat(64), standard_outdated: false, ...over,
  }
}

/** The source of truth: the layouts shipped in `priv/print_forms`. */
function shippedForms(dir: string): string[] {
  const layouts = readdirSync(dir)
    .filter((f) => f.endsWith('.json') && f !== 'messages.json')
    .map((f) => f.replace(/\.json$/, ''))
  // T-5358: a form shipped as a finished Word file has no layout.
  const templates = dir === PRINT_FORMS
    ? readdirSync(join(REPO, 'priv', 'print_templates')).map((f) => f.replace(/\.docx$/, ''))
    : []
  return [...layouts, ...templates].sort()
}

/** One `failed-file:` line per disagreement, naming the file that has no counterpart: the team's checks read
 *  it to tell the change that caused the red from a change that only met it (T-4641). */
function registryMismatches(registry: readonly string[], shipped: readonly string[]): string[] {
  const model = 'web/src/pages/admin/official-forms/officialFormsModel.ts'
  return [
    ...shipped.filter((id) => !registry.includes(id)).flatMap((id) => [
      `${id} is shipped but not in OFFICIAL_TEMPLATE_FORMS: add it to ${model}, with its code and name in officialFormsMessages.ts`,
      `failed-file: priv/print_forms/${id}.json`,
    ]),
    ...registry.filter((id) => !shipped.includes(id)).flatMap((id) => [
      `${id} is in OFFICIAL_TEMPLATE_FORMS but priv/print_forms/${id}.json does not exist`,
      `failed-file: ${model}`,
    ]),
  ]
}

const PRINT_FORMS = join(REPO, 'priv', 'print_forms')
const registryIds = OFFICIAL_TEMPLATE_FORMS.map((f) => f.id)

describe('T-5358 isShippedTemplateForm vs priv/print_templates', () => {
  it('names exactly the forms shipped as a Word file', () => {
    const shipped = readdirSync(join(REPO, 'priv', 'print_templates'))
      .filter((f) => f.endsWith('.docx'))
      .map((f) => f.replace(/\.docx$/, ''))
      .sort()
    expect(registryIds.filter(isShippedTemplateForm).sort()).toEqual(shipped)
  })
})

describe('M1 registry vs priv/print_forms', () => {
  it('has exactly the shipped forms, each with en/ru/kk code and name', () => {
    const problems = registryMismatches(registryIds, shippedForms(PRINT_FORMS))
    expect(problems, ['registry and priv/print_forms disagree', ...problems, ''].join('\n')).toEqual([])
    expect(new Set(registryIds).size).toBe(registryIds.length)
    for (const lang of ['en', 'ru', 'kk'] as const) {
      for (const f of OFFICIAL_TEMPLATE_FORMS) {
        expect(officialFormsMessages[lang][`officialForms.form.${f.id}.code`]).toBeTruthy()
        expect(officialFormsMessages[lang][`officialForms.form.${f.id}.name`]).toBeTruthy()
      }
    }
  })

  it('still fails on a real mismatch: a shipped form the registry lacks, a registry id that is not shipped', () => {
    const dir = mkdtempSync(join(tmpdir(), 'print-forms-'))
    try {
      for (const f of ['z1.json', 'hr_order_new.json', 'messages.json', 'notes.txt']) writeFileSync(join(dir, f), '{}')
      expect(shippedForms(dir)).toEqual(['hr_order_new', 'z1'])
      const problems = registryMismatches(['z1', 'gone'], shippedForms(dir))
      expect(problems.filter((l) => l.startsWith('failed-file:'))).toEqual([
        'failed-file: priv/print_forms/hr_order_new.json',
        'failed-file: web/src/pages/admin/official-forms/officialFormsModel.ts',
      ])
      expect(registryMismatches(['z1', 'hr_order_new'], shippedForms(dir))).toEqual([])
    } finally {
      rmSync(dir, { recursive: true, force: true })
    }
  })

  it('every form of the registry has a module label in every language', () => {
    for (const lang of ['en', 'ru', 'kk'] as const) {
      for (const f of OFFICIAL_TEMPLATE_FORMS) {
        expect(officialFormsMessages[lang][`officialForms.module.${f.module}`]).toBeTruthy()
      }
    }
  })
})

// The HR ids are read from priv/print_forms (`hr_` prefix): a new HR form edits no list in this file (T-4641).
describe('M1b the HR forms', () => {
  it('the forms of the HR module are exactly the shipped hr_ forms', () => {
    const hr = OFFICIAL_TEMPLATE_FORMS.filter((f) => f.module === 'hr').map((f) => f.id).sort()
    expect(hr.length).toBeGreaterThan(0)
    expect(hr).toEqual(shippedForms(PRINT_FORMS).filter((id) => id.startsWith('hr_')))
  })
})

describe('M2 formState', () => {
  it('standard, one active, two locales, draft, retired only', () => {
    expect(formState([])).toEqual({ active: [], draft: null })
    expect(formState([row({ status: 'retired' })])).toEqual({ active: [], draft: null })
    const a = row({ id: 'a', status: 'active', version_no: 3 })
    const k = row({ id: 'k', status: 'active', locale: 'kk', version_no: 2 })
    const d = row({ id: 'd', status: 'draft', version_no: 4 })
    const d2 = row({ id: 'd2', status: 'draft', version_no: 5 })
    const s = formState([a, k, d, d2])
    expect(s.active.map((r) => r.id)).toEqual(['a', 'k'])
    expect(s.draft?.id).toBe('d2')
  })
  it('rowsOf keeps one form, locale order then newest first', () => {
    const rows = [row({ id: '1', version_no: 1 }), row({ id: '2', version_no: 2, locale: 'default' }), row({ id: '3', version_no: 3 }), row({ id: '4', form: 'z2' })]
    expect(rowsOf(rows, 'z1').map((r) => r.id)).toEqual(['2', '3', '1'])
  })
})

describe('M3 refusal codes vs the Elixir source', () => {
  it('REFUSAL_CODES equals @codes of form_template.ex and every code has en/ru/kk text', () => {
    const src = readFileSync(join(REPO, 'lib', 'letflow', 'documents', 'form_template.ex'), 'utf8')
    const m = /@codes ~w\(([^)]*)\)a/.exec(src)
    expect(m).not.toBeNull()
    const elixir = m![1].trim().split(/\s+/)
    expect([...REFUSAL_CODES]).toEqual(elixir)
    for (const lang of ['en', 'ru', 'kk'] as const) {
      for (const code of elixir) expect(officialFormsMessages[lang][`officialForms.refusal.${code}`]).toBeTruthy()
    }
  })
})

describe('M4 placeParts', () => {
  it('reads the known keys in reading order and ignores the rest', () => {
    expect(placeParts({ table: 1, row: 2, cell: 5 })).toEqual([
      { key: 'table', value: '1' }, { key: 'row', value: '2' }, { key: 'cell', value: '5' },
    ])
    expect(placeParts({ paragraph: 12 })).toEqual([{ key: 'paragraph', value: '12' }])
    expect(placeParts({ part: 'word/header1.xml', company_text: 'SECRET', grid: 3 })).toEqual([{ key: 'part', value: 'word/header1.xml' }])
    expect(placeParts(null)).toEqual([])
  })
})

describe('M5 reason codes', () => {
  it('all match the server rule and have a text in every language', () => {
    for (const list of Object.values(REASON_CODES)) {
      for (const code of list) {
        expect(isReasonCode(code)).toBe(true)
        expect(knownReasonId(code)).toBe(`officialForms.reason.${code}`)
        for (const lang of ['en', 'ru', 'kk'] as const) expect(officialFormsMessages[lang][`officialForms.reason.${code}`]).toBeTruthy()
      }
    }
    expect(knownReasonId('superseded')).toBe('officialForms.reason.superseded')
    expect(knownReasonId('go_live')).toBeNull()
  })
})

describe('M6 conflictKey', () => {
  it('maps the three fixed texts, unknown 409, 403, 422', () => {
    const c = (detail: string) => conflictKey({ status: 409, details: { detail } })
    expect(c('template is not a draft')).toBe('officialForms.error.not_a_draft')
    expect(c('template is already retired')).toBe('officialForms.error.not_retirable')
    expect(c('only a retired template that was once active can be rolled back to')).toBe('officialForms.error.not_rollbackable')
    expect(c('something else')).toBe('officialForms.error.changed')
    expect(conflictKey({ status: 403 })).toBe('officialForms.error.forbidden')
    expect(conflictKey({ status: 422 })).toBe('officialForms.error.invalid')
    expect(conflictKey({ status: 500 })).toBe('officialForms.error.generic')
  })
})

describe('M7 rollbackable and file names', () => {
  it('only a retired row that was once active can be rolled back to', () => {
    expect(rollbackable({ status: 'retired', activated_at: '2026-11-01T00:00:00Z' })).toBe(true)
    expect(rollbackable({ status: 'retired', activated_at: null })).toBe(false)
    expect(rollbackable({ status: 'active', activated_at: '2026-11-01T00:00:00Z' })).toBe(false)
    expect(rollbackable({ status: 'draft', activated_at: null })).toBe(false)
  })
  it('fileNameOf reads a plain filename or falls back', () => {
    expect(fileNameOf('attachment; filename="z1-starter.docx"', 'x.docx')).toBe('z1-starter.docx')
    expect(fileNameOf(null, 'x.docx')).toBe('x.docx')
    expect(fileNameOf('attachment; filename="../evil"', 'x.docx')).toBe('x.docx')
  })
})

describe('M8 the forms the platform prints itself (T-4415)', () => {
  it('names the month sheet and no other form of the registry', () => {
    expect([...PLATFORM_RENDERED_FORMS]).toEqual(['hr_timesheet'])
    expect(usesCompanyTemplate('hr_timesheet')).toBe(false)
    for (const f of OFFICIAL_TEMPLATE_FORMS) {
      if (f.id === 'hr_timesheet') continue
      expect(usesCompanyTemplate(f.id)).toBe(true)
    }
  })

  it('the notice of such a form has a text in every language', () => {
    for (const lang of ['en', 'ru', 'kk'] as const) {
      expect(officialFormsMessages[lang]['officialForms.notice.platformRendered']).toBeTruthy()
      expect(officialFormsMessages[lang]['officialForms.notice.platformRenderedShort']).toBeTruthy()
    }
  })
})

describe('REQ-944 M1 currentCopy', () => {
  it('takes the active row of the language of the UI, else the active default row', () => {
    const ruActive = row({ id: 'ru-active', form: 'z1', locale: 'ru', status: 'active', version_no: 3 })
    const defaultActive = row({ id: 'default-active', form: 'z1', locale: 'default', status: 'active', version_no: 1 })
    const rows = [ruActive, defaultActive]
    expect(currentCopy(rows, 'z1', 'ru')?.id).toBe('ru-active')
    expect(currentCopy(rows, 'z1', 'kk')?.id).toBe('default-active')
    expect(currentCopy(rows, 'z1', 'en')?.id).toBe('default-active')
  })

  it('falls back to the newest draft of the pair when the pair has no active row', () => {
    const ruDraft = row({ id: 'ru-draft', form: 'z1', locale: 'ru', status: 'draft', version_no: 5 })
    const olderRuDraft = row({ id: 'ru-draft-old', form: 'z1', locale: 'ru', status: 'draft', version_no: 4 })
    const defaultDraft = row({ id: 'default-draft', form: 'z1', locale: 'default', status: 'draft', version_no: 2 })
    const rows = [ruDraft, olderRuDraft, defaultDraft]
    expect(currentCopy(rows, 'z1', 'ru')?.id).toBe('ru-draft')
    expect(currentCopy(rows, 'z1', 'kk')?.id).toBe('default-draft')
    expect(currentCopy(rows, 'z1', 'en')?.id).toBe('default-draft')
  })

  it('has no current copy when the form has only retired rows, or no row at all', () => {
    const retired = row({ id: 'retired', form: 'z1', locale: 'ru', status: 'retired' })
    expect(currentCopy([retired], 'z1', 'ru')).toBeNull()
    expect(currentCopy([], 'z1', 'ru')).toBeNull()
    expect(currentCopy([retired], 'z2', 'ru')).toBeNull()
  })

  it('never takes a retired row: its own flag is the history of that version', () => {
    const retired = row({ id: 'retired', form: 'z1', locale: 'ru', status: 'retired', standard_outdated: true })
    const active = row({ id: 'active', form: 'z1', locale: 'ru', status: 'active', version_no: 2 })
    const copy = currentCopy([retired, active], 'z1', 'ru')
    expect(copy?.id).toBe('active')
    expect(standardState(copy!)).toBe('current')
  })
})

describe('REQ-944 M2 standardState', () => {
  it('reads the flag of the row and its stored version, it never hashes anything', () => {
    expect(standardState({ standard_version: 'b'.repeat(64), standard_outdated: true })).toBe('outdated')
    expect(standardState({ standard_version: 'unknown', standard_outdated: false })).toBe('unknown')
    expect(standardState({ standard_version: 'a'.repeat(64), standard_outdated: false })).toBe('current')
  })
})
