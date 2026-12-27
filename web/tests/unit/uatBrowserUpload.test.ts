/** T-4937: the verb `upload` of the browser driver, without a browser and without a QA:
 *  1. the FORMAT check accepts the verb and refuses a bad kind (and a bad shape of the file);
 *  2. the BYTES the driver generates have the magic of the file they claim to be (a ZIP for the
 *     workbook, the PNG signature, valid JSON for the bundle);
 *  3. the driver attaches those bytes to the file input it finds behind the control the scenario
 *     names, and fails with one line when there is none. */
import { readFileSync } from 'node:fs'
import { inflateRawSync } from 'node:zlib'
import { join, resolve } from 'node:path'
import { describe, expect, it } from 'vitest'
import { ActorRegistry } from '../e2e/uat-browser/actors'
import { playScenario, type Session } from '../e2e/uat-browser/driver'
import { UPLOAD_KINDS, validateScenario, type Scenario } from '../e2e/uat-browser/format'
import { uploadFile, uploadFileOf } from '../e2e/uat-browser/uploads'

const ROOT = resolve(__dirname, '..', '..', '..')

/** A scenario with the one verb, in the shape of the format page. */
function scenario(ui: unknown[]): Record<string, unknown> {
  return {
    id: 'BP-TENANT-ADMIN-04-upload',
    mode: 'browser',
    language: 'en',
    viewport: '1440x900',
    steps: [{ id: 'U1', actor: 'admin', ui }],
    cleanup: [{ id: 'c1', actor: 'admin', do: { api: 'POST', path: '/api/v1/tenants/x/purge' }, expect: { status: 200 } }],
  }
}

/** The parts of a ZIP archive, read from its local headers: the name -> the text of the part.
 *  The numbers of a ZIP are little-endian. */
function zipParts(bytes: Uint8Array): Record<string, string> {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength)
  const decoder = new TextDecoder()
  const out: Record<string, string> = {}
  let at = 0
  while (at + 30 <= bytes.length && view.getUint32(at, true) === 0x04034b50) {
    const method = view.getUint16(at + 8, true)
    const packed = view.getUint32(at + 18, true)
    const nameLen = view.getUint16(at + 26, true)
    const extraLen = view.getUint16(at + 28, true)
    const name = decoder.decode(bytes.subarray(at + 30, at + 30 + nameLen))
    const dataAt = at + 30 + nameLen + extraLen
    const data = bytes.subarray(dataAt, dataAt + packed)
    out[name] = method === 8 ? inflateRawSync(data).toString('utf8') : Buffer.from(data).toString('utf8')
    at = dataAt + packed
  }
  return out
}

describe('the format check and the verb upload', () => {
  it('accepts the verb', () => {
    expect(validateScenario(scenario([{ upload: { 'Drop an .xlsx file here': { name: 'users.xlsx', from: 'generated:xlsx-users' } } }]))).toEqual([])
    expect(validateScenario(scenario([{ upload: { 'dropzone-input': { name: 'logo.png', from: 'generated:png-logo' } } }]))).toEqual([])
    expect(validateScenario(scenario([{ upload: { 'Drop a configuration file here': { name: 'bundle.json', from: 'generated:json-bundle' } } }]))).toEqual([])
  })

  it('refuses an unknown kind', () => {
    const problems = validateScenario(scenario([{ upload: { 'Drop an .xlsx file here': { name: 'users.pdf', from: 'generated:pdf' } } }]))
    expect(problems.join()).toMatch(/the kind "pdf" is not known \(known kinds: xlsx-users, png-logo, json-bundle, docx-two-column\)/)
  })

  it('refuses a file without a name, without a kind, or with a kind that is not generated', () => {
    expect(validateScenario(scenario([{ upload: { 'Drop an .xlsx file here': { from: 'generated:xlsx-users' } } }])).join()).toMatch(
      /needs a "name" \(the file name the browser sees\)/,
    )
    expect(validateScenario(scenario([{ upload: { 'Drop an .xlsx file here': { name: 'users.xlsx' } } }])).join()).toMatch(
      /needs a "from" of the form "generated:<kind>"/,
    )
    expect(validateScenario(scenario([{ upload: { 'Drop an .xlsx file here': { name: 'users.xlsx', from: 'xlsx-users' } } }])).join()).toMatch(
      /needs a "from" of the form "generated:<kind>"/,
    )
  })

  it('refuses a name of another type than the kind', () => {
    expect(validateScenario(scenario([{ upload: { 'Drop an .xlsx file here': { name: 'users.pdf', from: 'generated:xlsx-users' } } }])).join()).toMatch(
      /must end with "\.xlsx" \(the kind xlsx-users\)/,
    )
  })

  it('refuses a step that carries the bytes of a file', () => {
    expect(
      validateScenario(scenario([{ upload: { 'Drop an .xlsx file here': { name: 'users.xlsx', from: 'generated:xlsx-users', bytes: 'AAAA' } } }])).join(),
    ).toMatch(/only "name" and "from" are allowed \(the driver generates the bytes\)/)
  })

  it('refuses a verb with no control', () => {
    expect(validateScenario(scenario([{ upload: {} }])).join()).toMatch(/upload needs a control to attach the file to/)
    expect(validateScenario(scenario([{ upload: 'users.xlsx' }])).join()).toMatch(/upload needs a control to attach the file to/)
  })

  it('checks the visible text of a control against the catalogue, never a test id', () => {
    const catalogue = "const m = { drop: 'Drop an .xlsx file here' }"
    const withText = scenario([{ upload: { 'Drop an .xlsx file here': { name: 'users.xlsx', from: 'generated:xlsx-users' } } }])
    withText.catalogue = 'c.ts'
    expect(validateScenario(withText, catalogue)).toEqual([])
    const withTestId = scenario([{ upload: { 'dropzone-input': { name: 'users.xlsx', from: 'generated:xlsx-users' } } }])
    withTestId.catalogue = 'c.ts'
    expect(validateScenario(withTestId, catalogue)).toEqual([])
  })
})

describe('the bytes the driver generates', () => {
  it('the workbook is a ZIP with the parts of an xlsx and the three columns of the import', () => {
    const file = uploadFile('xlsx-users', 'abc123')
    expect(file.mimeType).toBe('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
    // the magic of a ZIP: "PK" and the signature of a local file header
    expect(Array.from(file.bytes.subarray(0, 4))).toEqual([0x50, 0x4b, 0x03, 0x04])
    const parts = zipParts(file.bytes)
    expect(Object.keys(parts).sort()).toEqual([
      '[Content_Types].xml',
      '_rels/.rels',
      'xl/_rels/workbook.xml.rels',
      'xl/workbook.xml',
      'xl/worksheets/sheet1.xml',
    ])
    const sheet = parts['xl/worksheets/sheet1.xml']
    // the columns the users import takes (Letflow.Identity.UserImport)
    expect(sheet).toContain('<t>username</t>')
    expect(sheet).toContain('<t>display_name</t>')
    expect(sheet).toContain('<t>email</t>')
    // two invented users, of the run itself
    expect(sheet).toContain('<t>uat-user-abc123-1</t>')
    expect(sheet).toContain('<t>uat-user-abc123-2</t>')
    expect(sheet).toContain('example.invalid')
  })

  it('the logo is a PNG', () => {
    const file = uploadFile('png-logo', 'abc123')
    expect(file.mimeType).toBe('image/png')
    expect(Array.from(file.bytes.subarray(0, 8))).toEqual([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a])
    // the IHDR chunk: the length, the type and the size of the image
    const head = new TextDecoder().decode(file.bytes.subarray(12, 16))
    expect(head).toBe('IHDR')
    const view = new DataView(file.bytes.buffer, file.bytes.byteOffset, file.bytes.byteLength)
    expect(view.getUint32(16, false)).toBe(32)
    expect(view.getUint32(20, false)).toBe(32)
  })

  it('the bundle is the JSON of the exported configuration', () => {
    const file = uploadFile('json-bundle', 'abc123')
    expect(file.mimeType).toBe('application/json')
    const bundle = JSON.parse(new TextDecoder().decode(file.bytes)) as Record<string, unknown>
    expect(bundle.bundle_schema_version).toBe('bpm/config-bundle/v2')
    expect(bundle.tenant_settings).toEqual({})
    expect(bundle.module_settings).toEqual([])
  })

  it('the own template is a two-column docx with the kk and ru names and no data of a person', () => {
    const file = uploadFile('docx-two-column', 'abc123')
    expect(file.name).toBe('own-template.docx')
    expect(Array.from(file.bytes.subarray(0, 2))).toEqual([0x50, 0x4b])
    const parts = zipParts(file.bytes)
    const body = parts['word/document.xml']
    expect(body).toContain('{{employee.kk}}')
    expect(body).toContain('{{employee.ru}}')
    expect(body).toContain('{{made_up_name}}')
    expect(body).toContain('<w:tbl>')
    expect(uploadFile('docx-two-column', 'other').bytes).toEqual(file.bytes)
  })

  it('the format page names every kind the format accepts', () => {
    const page = readFileSync(join(ROOT, 'docs', 'bp', 'uat-browser-scenario-format.md'), 'utf8')
    for (const kind of UPLOAD_KINDS) expect(page).toContain(`\`${kind}\``)
  })

  it('the file of a step keeps the name of the step and the bytes of the kind', () => {
    const file = uploadFileOf({ name: 'my-users.xlsx', from: 'generated:xlsx-users' }, 'abc123')
    expect(file.name).toBe('my-users.xlsx')
    expect(Array.from(file.bytes.subarray(0, 2))).toEqual([0x50, 0x4b])
    expect(() => uploadFileOf({ name: 'x.xlsx', from: 'generated:pdf' }, 'abc123')).toThrow(/the kind "pdf" is not known/)
  })
})

/** A page with one file input, found by the text of the control or by its test id. */
function fakePage(opts: { text?: string; testId?: string }): { page: unknown; attached: { name: string; mimeType: string; buffer: Buffer }[] } {
  const attached: { name: string; mimeType: string; buffer: Buffer }[] = []
  const missing = {
    first: () => missing,
    locator: () => missing,
    waitFor: async () => {
      throw new Error('not on the screen')
    },
    getAttribute: async () => null,
    setInputFiles: async () => {
      throw new Error('not on the screen')
    },
  }
  const input = {
    first: () => input,
    locator: () => missing,
    waitFor: async () => undefined,
    getAttribute: async (name: string) => (name === 'type' ? 'file' : null),
    setInputFiles: async (file: { name: string; mimeType: string; buffer: Buffer }) => {
      attached.push(file)
    },
  }
  // the text of the control: the input is BEHIND it (the drop zone holds a hidden input)
  const holder = {
    first: () => holder,
    locator: () => input,
    waitFor: async () => {
      throw new Error('not on the screen')
    },
    getAttribute: async () => null,
    setInputFiles: async () => {
      throw new Error('not on the screen')
    },
  }
  return {
    attached,
    page: {
      getByLabel: () => missing,
      getByText: (text: string) => (text === opts.text ? holder : missing),
      getByTestId: (id: string) => (id === opts.testId ? input : missing),
      locator: () => ({}),
      screenshot: async () => undefined,
      waitForTimeout: async () => undefined,
    },
  }
}

async function play(ui: unknown[], page: unknown): Promise<void> {
  const vars: Record<string, string> = { run_id: 'abc123' }
  const actors = new ActorRegistry<Session>(
    {},
    async () => ({ session: { page: page as never, context: {} as never, bearer: async () => 'Bearer admin' }, secrets: [] }),
    vars,
  )
  const s = scenario(ui) as unknown as Scenario
  await playScenario(s, actors, vars, {
    outDir: join(ROOT, 'web', 'test-results', 'uat-browser-upload'),
    base: 'https://qa.example',
    request: { fetch: async () => ({ status: () => 200, text: async () => '{}' }) } as never,
  })
}

describe('the driver attaches the file', () => {
  it('attaches the generated bytes to the input behind the control the scenario names', async () => {
    const { page, attached } = fakePage({ text: 'Drop an .xlsx file here' })
    await play([{ upload: { 'Drop an .xlsx file here': { name: 'users.xlsx', from: 'generated:xlsx-users' } } }], page)
    expect(attached).toHaveLength(1)
    expect(attached[0].name).toBe('users.xlsx')
    expect(attached[0].mimeType).toBe('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
    expect(Array.from(attached[0].buffer.subarray(0, 4))).toEqual([0x50, 0x4b, 0x03, 0x04])
  })

  it('attaches the file to a control named by its test id', async () => {
    const { page, attached } = fakePage({ testId: 'dropzone-input' })
    await play([{ upload: { 'dropzone-input': { name: 'logo.png', from: 'generated:png-logo' } } }], page)
    expect(attached).toHaveLength(1)
    expect(attached[0].name).toBe('logo.png')
    expect(Array.from(attached[0].buffer.subarray(0, 4))).toEqual([0x89, 0x50, 0x4e, 0x47])
  })

  it('fails the step with one line when the screen holds no file input', async () => {
    const { page, attached } = fakePage({ testId: 'dropzone-input' })
    await expect(play([{ upload: { 'Drop a logo image here': { name: 'logo.png', from: 'generated:png-logo' } } }], page)).rejects.toThrow(
      /^step U1 \| verb upload \| expected a file input for "Drop a logo image here" \| saw the screen holds no file input/,
    )
    expect(attached).toEqual([])
  })
})
