/** T-4937: the bytes a browser scenario attaches with the verb `upload`.
 *
 * The driver NEVER reads a file of the repository and NEVER carries the data of a person: every
 * kind of file is generated here, from a shape the product itself defines, so a run attaches
 * invented bytes:
 *
 *   - `xlsx-users`: a minimal workbook (a ZIP with the five parts of an xlsx) whose first sheet
 *     holds the three columns the users import takes (`username`, `display_name`, `email`,
 *     `Letflow.Identity.UserImport`) and two invented users;
 *   - `png-logo`: a 32x32 PNG built from its bytes (the logo write path checks the signature,
 *     `Letflow.Identity.TenantLogo`);
 *   - `json-bundle`: the shape of the exported company configuration (`Letflow.TenantConfigBundle`);
 *   - `docx-two-column`: a company's own official form template (0089): one Word table of two
 *     columns, `name.kk` on the left and `name.ru` on the right, with made-up text and one name
 *     no form knows (so the upload answers a warning).
 *
 * The bytes are built with Node's own zlib, so the driver needs no new dependency. The run id
 * makes the invented rows of a workbook unique, so a second run of the same scenario creates its
 * own rows and not the rows of the run before it. */
import { deflateRawSync, deflateSync } from 'node:zlib'
import { UPLOAD_KIND_INFO, UPLOAD_KINDS, type UploadKind } from './format'

export interface GeneratedFile {
  /** the file name the browser sees */
  name: string
  /** the media type the browser tells the server (a drop zone refuses a file of another type) */
  mimeType: string
  /** the bytes of the file */
  bytes: Uint8Array
}

const ENC = new TextEncoder()

function bytesOf(text: string): Uint8Array {
  return ENC.encode(text)
}

function u32(value: number): Uint8Array {
  const b = new Uint8Array(4)
  new DataView(b.buffer).setUint32(0, value >>> 0, false)
  return b
}

/** A ZIP holds its numbers LITTLE-endian; a PNG holds them big-endian (that is `u32`). */
function le16(value: number): Uint8Array {
  const b = new Uint8Array(2)
  new DataView(b.buffer).setUint16(0, value & 0xffff, true)
  return b
}

function le32(value: number): Uint8Array {
  const b = new Uint8Array(4)
  new DataView(b.buffer).setUint32(0, value >>> 0, true)
  return b
}

function concat(parts: Uint8Array[]): Uint8Array {
  const total = parts.reduce((n, p) => n + p.length, 0)
  const out = new Uint8Array(total)
  let at = 0
  for (const p of parts) {
    out.set(p, at)
    at += p.length
  }
  return out
}

/** The CRC of a ZIP part or of a PNG chunk (the polynomial of zlib). */
function crc32(bytes: Uint8Array): number {
  let crc = 0xffffffff
  for (const b of bytes) {
    crc ^= b
    for (let bit = 0; bit < 8; bit++) {
      crc = crc & 1 ? (crc >>> 1) ^ 0xedb88320 : crc >>> 1
    }
  }
  return (crc ^ 0xffffffff) >>> 0
}

/** A ZIP archive (deflated parts), the shape an xlsx is. The parts keep the order they are given
 *  in, so the archive is the same on every run. */
function zip(parts: { name: string; data: Uint8Array }[]): Uint8Array {
  const local: Uint8Array[] = []
  const central: Uint8Array[] = []
  let offset = 0
  for (const part of parts) {
    const name = bytesOf(part.name)
    const raw = part.data
    const packed = new Uint8Array(deflateRawSync(raw))
    const crc = crc32(raw)
    // The date and the time of the entries are the first day of the ZIP epoch: the archive does
    // not carry the clock of the run, so two runs of the same scenario produce the same bytes.
    const header = concat([
      le32(0x04034b50), le16(20), le16(0), le16(8), le16(0), le16(0x0021),
      le32(crc), le32(packed.length), le32(raw.length), le16(name.length), le16(0), name,
    ])
    local.push(header, packed)
    central.push(concat([
      le32(0x02014b50), le16(20), le16(20), le16(0), le16(8), le16(0), le16(0x0021),
      le32(crc), le32(packed.length), le32(raw.length), le16(name.length), le16(0), le16(0), le16(0),
      le16(0), le32(0), le32(offset), name,
    ]))
    offset += header.length + packed.length
  }
  const dir = concat(central)
  const end = concat([
    le32(0x06054b50), le16(0), le16(0), le16(parts.length), le16(parts.length), le32(dir.length), le32(offset), le16(0),
  ])
  return concat([...local, dir, end])
}

/** A PNG chunk: its length, its type, its data and the CRC of the two. */
function pngChunk(type: string, data: Uint8Array): Uint8Array {
  const body = concat([bytesOf(type), data])
  return concat([u32(data.length), body, u32(crc32(body))])
}

/** A PNG of one colour, built from its bytes (the signature is what the server checks). */
function png(width: number, height: number): Uint8Array {
  // Every row of the image: the filter byte (none) and three bytes per pixel.
  const raw = new Uint8Array(height * (1 + width * 3))
  let at = 0
  for (let y = 0; y < height; y++) {
    raw[at++] = 0
    for (let x = 0; x < width; x++) {
      raw[at++] = 0x2f
      raw[at++] = 0x6b
      raw[at++] = 0x63
    }
  }
  return concat([
    new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]),
    pngChunk('IHDR', concat([u32(width), u32(height), new Uint8Array([8, 2, 0, 0, 0])])),
    pngChunk('IDAT', new Uint8Array(deflateSync(raw))),
    pngChunk('IEND', new Uint8Array(0)),
  ])
}

const XML_HEAD = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'

function xmlText(text: string): string {
  return text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
}

const COLUMNS = ['A', 'B', 'C', 'D', 'E', 'F']

/** A workbook whose first sheet holds the given rows: the header row and the rows of data. */
function workbook(rows: string[][]): Uint8Array {
  const sheetRows = rows
    .map((cells, r) => {
      const line = r + 1
      const cellsXml = cells
        .map((text, c) => `<c r="${COLUMNS[c] ?? 'A'}${line}" t="inlineStr"><is><t>${xmlText(text)}</t></is></c>`)
        .join('')
      return `<row r="${line}">${cellsXml}</row>`
    })
    .join('')
  const parts = [
    {
      name: '[Content_Types].xml',
      data: bytesOf(
        `${XML_HEAD}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">` +
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
          '<Default Extension="xml" ContentType="application/xml"/>' +
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
          '</Types>',
      ),
    },
    {
      name: '_rels/.rels',
      data: bytesOf(
        `${XML_HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">` +
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>' +
          '</Relationships>',
      ),
    },
    {
      name: 'xl/workbook.xml',
      data: bytesOf(
        `${XML_HEAD}<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ` +
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
          '<sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>',
      ),
    },
    {
      name: 'xl/_rels/workbook.xml.rels',
      data: bytesOf(
        `${XML_HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">` +
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>' +
          '</Relationships>',
      ),
    },
    {
      name: 'xl/worksheets/sheet1.xml',
      data: bytesOf(
        `${XML_HEAD}<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">` +
          `<sheetData>${sheetRows}</sheetData></worksheet>`,
      ),
    },
  ]
  return zip(parts)
}

/** The workbook of the users import: the three columns it takes and two invented users. The
 *  addresses are of the reserved `.invalid` domain, so no mail of the run can reach a person. */
function usersWorkbook(runId: string): Uint8Array {
  const tag = runId.replace(/[^A-Za-z0-9_-]/g, '')
  const rows = [
    ['username', 'display_name', 'email'],
    [`uat-user-${tag}-1`, `UAT user ${tag} 1`, `uat-user-${tag}-1@example.invalid`],
    [`uat-user-${tag}-2`, `UAT user ${tag} 2`, `uat-user-${tag}-2@example.invalid`],
  ]
  return workbook(rows)
}

/** The company configuration bundle: the shape of the export (`Letflow.TenantConfigBundle`),
 *  with nothing in it, so an import of it changes nothing of the tenant. */
function configBundle(): Uint8Array {
  return bytesOf(
    JSON.stringify(
      {
        bundle_schema_version: 'bpm/config-bundle/v2',
        exported_at: '2026-01-01T00:00:00Z',
        tenant_settings: {},
        module_settings: [],
      },
      null,
      2,
    ),
  )
}

/** A company's own template of an official form: the names every HR card form knows, in two
 *  columns, and one made-up name the upload warns about. No text of a person. */
function twoColumnTemplate(): Uint8Array {
  const ns = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'
  const cell = (text: string) => `<w:tc><w:p><w:r><w:t>${xmlText(text)}</w:t></w:r></w:p></w:tc>`
  const rows = [
    ['Қызметкер: {{employee.kk}}', 'Работник: {{employee.ru}}'],
    ['Лауазымы: {{position.kk}}', 'Должность: {{position.ru}}'],
    ['Ескертпе', 'Примечание: {{made_up_name}}'],
  ]
  const table = rows.map((r) => `<w:tr>${r.map(cell).join('')}</w:tr>`).join('')
  return zip([
    {
      name: '[Content_Types].xml',
      data: bytesOf(
        `${XML_HEAD}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">` +
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
          '<Default Extension="xml" ContentType="application/xml"/>' +
          '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' +
          '</Types>',
      ),
    },
    {
      name: '_rels/.rels',
      data: bytesOf(
        `${XML_HEAD}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">` +
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>' +
          '</Relationships>',
      ),
    },
    {
      name: 'word/document.xml',
      data: bytesOf(`${XML_HEAD}<w:document ${ns}><w:body><w:tbl>${table}</w:tbl><w:p/></w:body></w:document>`),
    },
  ])
}

/** True when the name is one of the kinds the driver can generate. */
export function isUploadKind(value: string): value is UploadKind {
  return (UPLOAD_KINDS as readonly string[]).includes(value)
}

/** The bytes of a kind, with the name and the media type the screen expects. */
export function uploadFile(kind: UploadKind, runId: string): GeneratedFile {
  const info = UPLOAD_KIND_INFO[kind]
  const builders: Record<UploadKind, () => Uint8Array> = {
    'xlsx-users': () => usersWorkbook(runId),
    'png-logo': () => png(32, 32),
    'json-bundle': configBundle,
    'docx-two-column': twoColumnTemplate,
  }
  const bytes = builders[kind]()
  return { name: info.defaultName, mimeType: info.mimeType, bytes }
}

/**
 * The file of a step: the name the scenario gives and the bytes of the kind it names. The step
 * carries no bytes and no path: the driver builds them, so a run never attaches a file of the
 * repository and never the data of a person.
 */
export function uploadFileOf(spec: { name?: unknown; from?: unknown }, runId: string): GeneratedFile {
  const from = typeof spec.from === 'string' ? spec.from : ''
  const kind = from.startsWith('generated:') ? from.slice('generated:'.length) : ''
  if (!isUploadKind(kind)) throw new Error(`upload: the kind "${kind}" is not known`)
  const file = uploadFile(kind, runId)
  const name = typeof spec.name === 'string' && spec.name.trim() !== '' ? spec.name : file.name
  return { ...file, name }
}
