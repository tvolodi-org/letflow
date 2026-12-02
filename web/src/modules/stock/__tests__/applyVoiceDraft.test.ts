/** T-3562: the pure rules of A7 (draft -> form values). */
import { describe, expect, it } from 'vitest'
import { applyVoiceDraft, fillVoiceItem, type VoiceDraft } from '../voice/applyVoiceDraft'
import { MAX_LINES, emptyForm, emptyLine } from '../documents/documentsModel'

const cat = { baseUomId: (id: string) => (id === 'i1' ? 'u-kg' : undefined) }
const item = (id: string) => ({ id, code: `C${id}`, name: `N${id}`, baseUnit: 'kg' })
const place = (id: string) => ({ id, code: id, name: `P${id}` })
const draft = (o: Partial<VoiceDraft>): VoiceDraft => ({ kind: 'receipt', items: [], ...o })

describe('applyVoiceDraft', () => {
  it('another kind changes nothing and names the heard kind', () => {
    const f = emptyForm('receipt')
    const r = applyVoiceDraft(f, draft({ kind: 'issue', items: [item('i1')], location: place('L1') }), cat)
    expect(r.form).toBe(f)
    expect(r.outcome).toEqual({ status: 'wrong_kind', heardKind: 'issue' })
  })
  it('receipt: place, first empty line gets item, base unit and quantity', () => {
    const r = applyVoiceDraft(emptyForm('receipt'), draft({ items: [item('i1')], location: place('L1'), quantity: '5' }), cat)
    expect(r.form.locationId).toBe('L1')
    expect(r.form.lines[0]).toMatchObject({ itemId: 'i1', uomId: 'u-kg', quantity: '5', lotId: '' })
    expect(r.outcome.status).toBe('filled')
  })
  it('transfer fills from and to', () => {
    const r = applyVoiceDraft(emptyForm('transfer'), draft({ kind: 'transfer', location: place('A'), toLocation: place('B') }), cat)
    expect(r.form.from.locationId).toBe('A')
    expect(r.form.to.locationId).toBe('B')
    expect(r.form.locationId).toBe('')
    expect(r.outcome.status).toBe('place_only')
  })
  it('a place outside the picker is not set and is not reported as filled', () => {
    const r = applyVoiceDraft(emptyForm('receipt'), draft({ location: place('L9') }), { ...cat, hasPlace: () => false })
    expect(r.form.locationId).toBe('')
    expect(r.missingPlaces).toHaveLength(1)
    expect(r.outcome.status).toBe('nothing')
  })
  it('a typed place is never cleared or replaced', () => {
    const f = { ...emptyForm('receipt'), locationId: 'typed' }
    const r = applyVoiceDraft(f, draft({ location: place('L1') }), cat)
    expect(r.form.locationId).toBe('typed')
    expect(r.places).toEqual([])
  })
  it('a non-empty first line gets a new line; the old one is untouched', () => {
    const f = emptyForm('receipt')
    f.lines = [{ ...emptyLine(), itemId: 'x', quantity: '1' }]
    const r = applyVoiceDraft(f, draft({ items: [item('i1')], quantity: '2' }), cat)
    expect(r.form.lines).toHaveLength(2)
    expect(r.form.lines[0].itemId).toBe('x')
    expect(r.form.lines[1]).toMatchObject({ itemId: 'i1', quantity: '2' })
  })
  it('several items: a choice, no line filled', () => {
    const r = applyVoiceDraft(emptyForm('receipt'), draft({ items: [item('i1'), item('i2')], quantity: '3' }), cat)
    expect(r.outcome).toEqual({ status: 'choose', items: [item('i1'), item('i2')], quantity: '3' })
    expect(r.form.lines[0].itemId).toBe('')
  })
  it('nothing heard: message state, form equal', () => {
    const f = emptyForm('receipt')
    const r = applyVoiceDraft(f, draft({}), cat)
    expect(r.outcome.status).toBe('nothing')
    expect(r.form).toEqual(f)
  })
  it('never touches org unit, responsible, supplier, date or note', () => {
    const f = { ...emptyForm('receipt'), orgUnitId: 'o', responsibleId: 'r', counterpartyId: 's', receivedOn: '2026-01-01', note: 'n', eventTime: 't' }
    const r = applyVoiceDraft(f, draft({ items: [item('i1')], location: place('L1'), quantity: '1' }), cat)
    expect(r.form).toMatchObject({ orgUnitId: 'o', responsibleId: 'r', counterpartyId: 's', receivedOn: '2026-01-01', note: 'n', eventTime: 't' })
  })
  it('the line cap holds', () => {
    const f = emptyForm('receipt')
    f.lines = Array.from({ length: MAX_LINES }, () => ({ ...emptyLine(), itemId: 'x' }))
    const r = fillVoiceItem(f, item('i1'), '1', cat)
    expect(r.full).toBe(true)
    expect(r.form.lines).toHaveLength(MAX_LINES)
  })
})
