/** DocumentForm — GH 3769 / REQ-722. The draft form of a receipt, an issue and a write off: create (POST) and edit
 *  (PUT, the whole header and the whole line list). Checks before sending mirror the server so the user is told
 *  early; the server stays the authority and its refusals are shown next to the named field or line, else in a banner.
 *  Assumptions (owner may change at GATE B): event time is entered in the tenant time zone (Asia/Almaty until the
 *  tenant setting exists); pickers list active records, first 200; the unit is the item's base unit. */
import { useEffect, useRef, useState } from 'react'
import { useIntl } from 'react-intl'
import { Link, useNavigate } from 'react-router-dom'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import { VoicePanel } from '../voice/VoicePanel'
import { FieldMic, NoteMic } from '../voice/FieldMic'
import { useAuth } from '@/auth/AuthContext'
import { useAccess } from '@/auth/access/useAccess'
import { useFocusFirstInvalid } from '@/components/ui/doc/useFocusFirstInvalid'
import { DocBar, DocCard, DocEdit, DocFields, useDocTabs } from '@/components/ui/doc/DocLayout'
import { firstProblemTab, paneOfKey, problemsByPane } from '@/components/ui/doc/docLayouts'
import { DocumentTabs } from './DocumentTabs'
import { Banner } from '@/components/ui/Banner'
import { Button } from '@/components/ui/Button'
import { Field } from '@/components/ui/Field'
import { DateField, DateTimeField } from '@/components/ui/DateField'
import { PermissionDenied } from '@/components/ui/PermissionDenied'
import { Select, type PickerEmptyState } from '@/components/ui/Select'
import { RefPicker } from '@/components/ui/RefPicker'
import { usePhoneLayout } from '@/components/ui/layout/usePhoneLayout'

/** The empty state of a picker of this form: the text (what is missing) is always given. */
type PickerEmpty = PickerEmptyState & { text: string }
import { linkedEmployeeId } from '@/lib/references'
import { usePickerOptions, usePickerState, anyPickerTruncated, listed, loadLast, refOptions, saveLast } from '../register/stockPickers'
import { TruncatedNotice } from '@/components/ui/TruncatedNotice'
import { MAX_ROWS } from '@/lib/entities/fetchAllRecords'
import { stockQueryKeys } from '../register/stockQueryKeys'
import { LOCATIONS_WRITE, ORG_EMPLOYEES_WRITE, ORG_STRUCTURE_WRITE, STOCK_POST, STOCK_READ } from '../stockPermissions'
import { documentsApi, type StockDocument } from './documents.api'
import { useStockNegativeBalance } from './useStockNegativeBalance'
import { LinesEditor, stockSavedLineCount } from './LinesEditor'
import { sameLines } from './openingImport'
import { SideGroup } from './SideGroup'
import {
  TEXT_MAX,
  WRITE_OFF_REASONS,
  buildBody,
  creatableKinds,
  documentErrorInfo,
  emptyForm,
  formFromDocument,
  isOpening,
  isTwoSide,
  placeError,
  validateForm,
  type DocKind,
  type FormState,
  type SideForm,
} from './documentsModel'

export interface DocumentFormProps {
  kind?: DocKind
  /** Edit mode: the loaded draft. */
  doc?: StockDocument
  /** Called with the saved document. */
  onDone: (saved: StockDocument) => void
  onCancel: () => void
  /** Title of the bar. */
  title: string
  /** Narrow screens: back to the list. */
  onBack?: () => void
  /** Create: shows the Kind select at the top of the header card. */
  onKindChange?: (kind: DocKind) => void
}

export function DocumentForm({ kind = 'receipt', doc, onDone, onCancel, ...props }: DocumentFormProps) {
  const onKindChange = props.onKindChange
  // T-5428: on a phone the form has one way back (the arrow above the name).
  const phone = usePhoneLayout()
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const { can, userId } = useAccess()
  const { session } = useAuth()
  const tenantId = session?.tenant_id ?? ''
  const qc = useQueryClient()
  const [form, setForm] = useState<FormState>(() => (doc ? formFromDocument(doc) : emptyForm(kind)))
  const negativeBalanceLines = useStockNegativeBalance(form, tenantId, can(STOCK_POST) && can(STOCK_READ))
  const [errors, setErrors] = useState<Record<string, string>>({})
  /** REQ-775 AC4: the line the server refused (it names it with `line_no`). The lines of a long document are
   *  virtual rows, so the refused line is brought into view and focused; the token counts the refusals, so the
   *  same line refused twice jumps twice. */
  const [focusRequest, setFocusRequest] = useState<{ line: number; token: number } | null>(null)
  const focusToken = useRef(0)
  const [banner, setBanner] = useState<string | null>(null)
  const [attempted, setAttempted] = useState(false)
  /* T-5435: the badge of the tab shows the number of the lines the editor shows (a document that was not
   *  touched has no line yet), so the badge and the count of the toolbar of the editor are one number. */
  const [lineCount, setLineCount] = useState<number | undefined>(undefined)
  const { tabsLayout, setTab } = useDocTabs()
  const focusInvalid = useFocusFirstInvalid()
  const orgList = usePickerState('org_unit', [], true, true)
  const locationList = usePickerState('location_node', [], true, true)
  const employeeList = usePickerState('org_employee', [], true, true)
  const orgUnits = orgList.options
  const locations = locationList.options
  const employees = employeeList.options
  const counterparties = usePickerOptions('catalog_counterparty', [], form.kind === 'receipt', true)
  const items = usePickerOptions('catalog_item', [], true, true)
  // T-3577: the values this user saved last are proposed again while they are still in the active list.
  const userKey = `${tenantId}.${userId}`
  const last = loadLast(userKey)
  // T-1528: the signed-in user's linked employee is proposed as the responsible (the From side of two-side kinds, never
  // the To side), once, until the user touches the field. Opening kinds have no responsible field.
  const respTouched = useRef(doc !== undefined)
  /** REQ-848: idempotency key for create. Same body after a network error reuses the key; a changed body gets a new one. */
  const createAttempt = useRef<{ fingerprint: string; key: string } | null>(null)
  const linked = linkedEmployeeId(userId, employees)
  const respDefault = linked ?? listed(employees, last.responsibleId)
  const twoKind = isTwoSide(form.kind)
  const respValue = twoKind ? form.from.responsibleId : form.responsibleId
  useEffect(() => {
    if (respTouched.current || respDefault === null || isOpening(form.kind) || respValue !== '') return
    setForm((f) => (isTwoSide(f.kind) ? { ...f, from: { ...f.from, responsibleId: respDefault } } : { ...f, responsibleId: respDefault }))
  }, [respDefault, form.kind, respValue])
  // T-3577 (replaces the "exactly one" rule of T-3533): the department is the last used one, else the first active one, on
  // both sides of a two-side kind, once and never over a choice of the user. A saved draft is left as it is.
  const orgTouched = useRef(doc !== undefined)
  const orgDefault = listed(orgUnits, last.orgUnitId) ?? orgUnits[0]?.value ?? null
  useEffect(() => {
    if (orgTouched.current || orgDefault === null) return
    orgTouched.current = true
    const fill = <T extends { orgUnitId: string }>(v: T): T => (v.orgUnitId === '' ? { ...v, orgUnitId: orgDefault } : v)
    setForm((f) => (isTwoSide(f.kind) ? { ...f, from: fill(f.from), to: fill(f.to) } : fill(f)))
  }, [orgDefault])
  // The last used location: the From side only (a proposed To would make a transfer's sides equal); a hand over starts
  // its To side as the From one, as it does for a user's choice.
  const locTouched = useRef(doc !== undefined)
  const toTouched = useRef(doc !== undefined)
  const locDefault = listed(locations, last.locationId)
  useEffect(() => {
    if (locTouched.current || locDefault === null || isOpening(form.kind)) return
    locTouched.current = true
    const fill = <T extends { locationId: string }>(v: T): T => (v.locationId === '' ? { ...v, locationId: locDefault } : v)
    setForm((f) => {
      if (!isTwoSide(f.kind)) return fill(f)
      return { ...f, from: fill(f.from), to: f.kind === 'hand_over' && !toTouched.current ? fill(f.to) : f.to }
    })
  }, [locDefault, form.kind])
  // T-3533: the proposed receive date follows the event day until the user touches it (a back-dated event must not be
  // refused for a date the user never chose: received_on_after_event).
  const receivedTouched = useRef(doc !== undefined)
  const patch = (p: Partial<FormState>) => {
    if (p.responsibleId !== undefined) respTouched.current = true
    if (p.orgUnitId !== undefined) orgTouched.current = true
    if (p.locationId !== undefined) locTouched.current = true
    if (p.receivedOn !== undefined) receivedTouched.current = true
    const eventDay = p.eventTime?.slice(0, 10)
    setForm((f) => ({ ...f, ...p, ...(eventDay && f.kind === 'receipt' && !receivedTouched.current ? { receivedOn: eventDay } : {}) }))
  }
  // Hand over (REQ-723, owner may change at GATE B): the To department and location start as the From ones until To is touched.
  const patchSide = (side: 'from' | 'to', p: Partial<SideForm>) =>
    setForm((f) => {
      if (side === 'from' && p.responsibleId !== undefined) respTouched.current = true
      if (side === 'to') toTouched.current = true
      if (p.orgUnitId !== undefined) orgTouched.current = true
      if (side === 'from' && p.locationId !== undefined) locTouched.current = true
      const next = { ...f, [side]: { ...f[side], ...p } }
      if (side === 'from' && f.kind === 'hand_over' && !toTouched.current) {
        const copy: Partial<SideForm> = {}
        if (p.orgUnitId !== undefined) copy.orgUnitId = p.orgUnitId
        if (p.locationId !== undefined) copy.locationId = p.locationId
        next.to = { ...f.to, ...copy }
      }
      return next
    })
  const edit = doc !== undefined

  /** T-3584: a save by voice for posting keeps the form open (the confirmation dialogue runs on it); onDone follows the dialogue. */
  const quietSave = useRef(false)
  const lastSaved = useRef<StockDocument | null>(null)
  const saveFail = useRef<'invalid' | 'refused'>('invalid')
  const save = useMutation({
    mutationFn: (body: Record<string, unknown>) => {
      // A voice save keeps the form open: later saves of a created draft replace it (no second document).
      const target = doc ?? lastSaved.current
      if (target) return documentsApi.replace(target.id, body)
      const fingerprint = JSON.stringify(body)
      const key = createAttempt.current?.fingerprint === fingerprint ? createAttempt.current.key : crypto.randomUUID()
      createAttempt.current = { fingerprint, key }
      return documentsApi.create(body, key)
    },
    onSuccess: async (saved) => {
      createAttempt.current = null
      saveLast(userKey, twoKind ? form.from : form)
      await qc.invalidateQueries({ queryKey: stockQueryKeys.documentsAll(tenantId) })
      if (doc) await qc.invalidateQueries({ queryKey: stockQueryKeys.document(tenantId, doc.id) })
      if (quietSave.current) lastSaved.current = saved
      else onDone(saved)
    },
    onError: (e) => {
      const placed = placeError(e)
      if (placed.key) {
        setErrors({ [placed.key]: placed.messageId })
        // REQ-775 AC4: a refusal that names a line brings that line into view and gives it the focus (the rows
        // of the lines are virtual, so a far line would be marked out of sight). A refusal that names a header
        // field keeps the focus in the header - the header goes first.
        const line = documentErrorInfo(e).lineNo
        if (line !== undefined) setFocusRequest({ line: line - 1, token: ++focusToken.current })
        else focusInvalid()
        if (tabsLayout) setTab(paneOfKey(placed.key))
      } else setBanner(t(placed.messageId))
    },
  })

  if (!can(STOCK_POST)) return <PermissionDenied />

  const submit = () => {
    setBanner(null)
    setAttempted(true)
    const check = validateForm(form)
    setErrors(check.errors)
    if (Object.keys(check.errors).length > 0) {
      // Tab layout: Save moves to the first tab with a problem (the badge on the other tab keeps its count).
      const first = firstProblemTab(problemsByPane(check.errors))
      if (tabsLayout && first) setTab(first)
      focusInvalid()
      return
    }
    save.mutate(buildBody(form))
  }
  /** T-3584: the Save button's own path (same validation, same request) for the voice commands; null = refused. */
  const voiceSave = async (quiet: boolean): Promise<StockDocument | null> => {
    setBanner(null)
    setAttempted(true)
    const check = validateForm(form)
    setErrors(check.errors)
    if (Object.keys(check.errors).length > 0) { focusInvalid(); saveFail.current = 'invalid'; return null }
    quietSave.current = quiet
    try { return await save.mutateAsync(buildBody(form)) } catch { saveFail.current = 'refused'; return null } finally { quietSave.current = false }
  }
  const err = (key: string) => (errors[`header.${key}`] ? t(errors[`header.${key}`]) : undefined)
  const receipt = form.kind === 'receipt'
  const two = isTwoSide(form.kind)
  const opening = isOpening(form.kind)
  const orgFixedSide = form.kind === 'return' ? 'to' : 'from'

  // Import from Excel: only an opening draft that is saved, has its external reference pair and has no unsaved edits.
  const saved = doc ? formFromDocument(doc) : undefined
  const importReason = !doc || !saved
    ? t('stock.doc.import.saveFirst')
    : saved.externalRefSystem === '' || saved.externalRefId === ''
      ? t('stock.doc.import.noRef')
      : !sameLines(form.lines, saved.lines) || form.externalRefSystem !== saved.externalRefSystem || form.externalRefId !== saved.externalRefId
        ? t('stock.doc.import.dirty')
        : undefined
  const importer = opening
    ? {
        documentId: doc?.id ?? '',
        disabledReason: importReason,
        onImported: (fresh: StockDocument) => {
          patch({ lines: formFromDocument(fresh).lines })
          void qc.invalidateQueries({ queryKey: stockQueryKeys.documentsAll(tenantId) })
          void qc.invalidateQueries({ queryKey: stockQueryKeys.document(tenantId, fresh.id) })
        },
      }
    : undefined

  // Why a field of a new document is empty (never a silent one); a list that cannot be read is said on a draft too.
  const hintOf = (list: typeof orgList, value: string, reason: string) =>
    list.error !== null
      ? intl.formatMessage({ id: 'stock.doc.default.listError' }, { error: list.error })
      : edit || list.loading || value !== '' ? undefined : t(`stock.doc.default.${reason}`)
  const fromValues = two ? form.from : form
  // REQ-959: a picker whose list is empty says what is missing, why the document needs it and links to the screen
  // that creates it. The link is drawn only for a person who may create the record; the text never changes with
  // the role. A list that still loads, or that failed to load, is not an empty list: it says so in its own hint.
  const pickerEmpty = (list: typeof orgList, empty: PickerEmpty): PickerEmpty | undefined =>
    list.loading || list.error !== null || list.options.length > 0 ? undefined : empty
  const orgUnitEmpty = pickerEmpty(orgList, {
    text: t('stock.doc.default.noOrgUnit'),
    reason: t('stock.doc.picker.orgUnitReason'),
    link: can(ORG_STRUCTURE_WRITE) ? <Link to="/admin/org/units">{t('stock.doc.picker.createOrgUnit')}</Link> : undefined,
  })
  const locationEmpty = pickerEmpty(locationList, {
    text: t('stock.doc.picker.noPlace'),
    reason: t('stock.doc.picker.noPlaceReason'),
    link: can(LOCATIONS_WRITE) ? <Link to="/admin/locations">{t('stock.doc.picker.createPlace')}</Link> : undefined,
  })
  const responsibleEmpty = pickerEmpty(employeeList, {
    text: t('stock.doc.picker.noEmployee'),
    reason: t('stock.doc.picker.noEmployeeReason'),
    link: can(ORG_EMPLOYEES_WRITE) ? <Link to="/admin/org/employees">{t('stock.doc.picker.createEmployee')}</Link> : undefined,
  })
  const hints = {
    // The empty state of a picker carries the same words as its hint; it draws alone.
    orgUnitId: orgUnitEmpty !== undefined ? undefined : hintOf(orgList, fromValues.orgUnitId, orgUnits.length === 0 ? 'noOrgUnit' : 'orgUnit'),
    locationId: locationEmpty !== undefined ? undefined : hintOf(locationList, fromValues.locationId, 'location'),
    responsibleId: responsibleEmpty !== undefined ? undefined : hintOf(employeeList, fromValues.responsibleId, linked === null && !anyPickerTruncated(employees) ? 'notLinked' : 'responsible'),
  }
  // REQ-959, criterion 9: the Save is never silently inert. Where a required reference of the form is missing,
  // the Save is blocked and the block says why: the empty state of that picker stands next to the field.
  const missingTextsOf = (orgUnitId: string, locationId: string, responsibleId: string): string[] => {
    const texts: string[] = []
    if (orgUnitId === '' && orgUnitEmpty !== undefined) texts.push(orgUnitEmpty.text)
    if (locationId === '' && locationEmpty !== undefined) texts.push(locationEmpty.text)
    if (responsibleId === '' && responsibleEmpty !== undefined) texts.push(responsibleEmpty.text)
    return texts
  }
  const missingTexts = [...new Set(two
    ? [...missingTextsOf(form.from.orgUnitId, form.from.locationId, form.from.responsibleId), ...missingTextsOf(form.to.orgUnitId, form.to.locationId, form.to.responsibleId)]
    : opening
      ? missingTextsOf(form.orgUnitId, '', '')
      : missingTextsOf(form.orgUnitId, form.locationId, form.responsibleId))]
  const saveBlocked = missingTexts.length > 0
  const voiceCatalog = { hasPlace: (id: string) => locations.some((o) => o.value === id), baseUomId: (id: string) => { const u = items.find((o) => o.value === id)?.fields?.['base_uom_id']; return typeof u === 'string' ? u : undefined } }
  const E = DocEdit
  return (
    <>
      <DocBar
        editing
        title={<span>{props.title}</span>}
        onBack={props.onBack}
        backLabel={t('stock.doc.back')}
        actions={
          <>
            <Button variant="primary" loading={save.isPending} onClick={submit} disabled={saveBlocked} title={saveBlocked ? missingTexts.join(' ') : undefined}>
              {t('stock.doc.save')}
            </Button>
            {/* T-5428: on a phone the form has ONE way back - the arrow above the name; the second
                back button took the user to the same place twice. */}
            {!phone && (
              <Button variant="ghost" onClick={onCancel}>
                {t('stock.doc.dialog.back')}
              </Button>
            )}
          </>
        }
      >
        {banner && <Banner tone="danger">{banner}</Banner>}
        {anyPickerTruncated(orgUnits, locations, employees, counterparties) && <TruncatedNotice messageId="stock.pickers.truncated" count={MAX_ROWS} />}
        {can(STOCK_POST) && ['receipt', 'issue', 'transfer'].includes(form.kind) && <VoicePanel key={form.kind} kind={form.kind} form={form} onForm={setForm} catalog={voiceCatalog}
          onSave={async () => ((await voiceSave(true)) !== null ? 'saved' : saveFail.current)}
          saveFirst={async () => (await voiceSave(true))?.id ?? null}
          onPostClosed={(done) => {
            const d = lastSaved.current
            if (!done || !d) return
            // A posted document: the detail and the list must show the new state, as the Issue/Post buttons do.
            void Promise.all([qc.invalidateQueries({ queryKey: stockQueryKeys.document(tenantId, d.id) }), qc.invalidateQueries({ queryKey: stockQueryKeys.documentsAll(tenantId) })]).then(() => onDone(d))
          }} />}
      </DocBar>
      <DocumentTabs lineCount={lineCount ?? stockSavedLineCount(form.lines)} problems={problemsByPane(errors)} />
      <DocCard area="header" title={t('stock.doc.header')} data-testid="document-form">
        <DocFields editing>
          {onKindChange && (
            <E full>
              <Select
                label={t('stock.doc.col.kind')}
                value={form.kind}
                onChange={(k) => onKindChange(k as DocKind)}
                options={creatableKinds(can).map((k) => ({ value: k, label: t(`stock.doc.kind.${k}`) }))}
              />
            </E>
          )}
          {!onKindChange && (
            <E full>
              <p>{t(`stock.doc.kind.${form.kind}`)}</p>
            </E>
          )}
          {!opening && (
            <E full>
              <DateTimeField label={t('stock.col.time')} error={err('eventTime')} value={form.eventTime} onChange={(eventTime) => patch({ eventTime })} />
            </E>
          )}
          {two && errors['sides'] && <p role="alert">{t(errors['sides'])}</p>}
          {two && (['from', 'to'] as const).map((side) => (
            <SideGroup
              key={side}
              side={side}
              value={form[side]}
              onChange={(p) => patchSide(side, p)}
              errors={errors}
              orgUnits={orgUnits}
              locations={locations}
              employees={employees}
              orgUnitFixed={edit && side === orgFixedSide}
              hints={side === 'from' ? hints : undefined}
              emptyStates={{ orgUnit: orgUnitEmpty, location: locationEmpty, responsible: responsibleEmpty }}
            />
          ))}
          {!two && (<>
          <E full>
            {!edit ? (
            /* REQ-965 (T-5333): the microphone stands INSIDE the box of the field, so the field has no room
               for the long word of the shared picker ("Search by name or code"): the kk variant was cut
               under it. These fields take the short word of the family ("Choose"), the word the plain list
               of the family showed. */
            <FieldMic target="org_unit" field={t('stock.col.orgUnit')} options={orgUnits} onPick={(orgUnitId) => patch({ orgUnitId })}>
              {(mic) => (
                <>
              <RefPicker
                label={t('stock.col.orgUnit')}
                value={form.orgUnitId}
                onChange={(orgUnitId) => patch({ orgUnitId: orgUnitId ?? '' })}
                options={refOptions(orgUnits)}
                display="codeName"
                error={err('orgUnitId')}
                disabled={edit}
                hint={hints.orgUnitId ?? (edit ? t('stock.doc.orgUnitFixed') : undefined)}
                emptyState={form.orgUnitId === '' ? orgUnitEmpty : undefined}
                trailing={mic.button}
                placeholder={t('stock.doc.pick')}
                data-testid="stock-picker-org-unit"
              />
                  {mic.block}
                </>
              )}
            </FieldMic>
            ) : (
            <RefPicker
              label={t('stock.col.orgUnit')}
              value={form.orgUnitId}
              onChange={(orgUnitId) => patch({ orgUnitId: orgUnitId ?? '' })}
              options={refOptions(orgUnits)}
              display="codeName"
              error={err('orgUnitId')}
              disabled={edit}
              hint={hints.orgUnitId ?? (edit ? t('stock.doc.orgUnitFixed') : undefined)}
              emptyState={form.orgUnitId === '' ? orgUnitEmpty : undefined}
              data-testid="stock-picker-org-unit"
            />
            )}
                      </E>
          {!opening && (<>
          <E full>
            <FieldMic target="location" field={t('stock.col.location')} options={locations} onPick={(locationId) => patch({ locationId })}>
              {(mic) => (
                <>
              <RefPicker
                label={t('stock.col.location')}
                value={form.locationId}
                onChange={(locationId) => patch({ locationId: locationId ?? '' })}
                options={refOptions(locations)}
                error={err('locationId')}
                hint={hints.locationId}
                emptyState={form.locationId === '' ? locationEmpty : undefined}
                trailing={mic.button}
                placeholder={t('stock.doc.pick')}
                data-testid="stock-picker-location"
              />
                  {mic.block}
                </>
              )}
            </FieldMic>
          </E>
          <E full>
            <FieldMic target="responsible" field={t('stock.col.responsible')} options={employees} onPick={(responsibleId) => patch({ responsibleId })}>
              {(mic) => (
                <>
              <RefPicker
                label={t('stock.col.responsible')}
                value={form.responsibleId}
                onChange={(responsibleId) => patch({ responsibleId: responsibleId ?? '' })}
                options={refOptions(employees)}
                error={err('responsibleId')}
                hint={hints.responsibleId}
                emptyState={form.responsibleId === '' ? responsibleEmpty : undefined}
                trailing={mic.button}
                placeholder={t('stock.doc.pick')}
                data-testid="stock-picker-responsible"
              />
                  {mic.block}
                </>
              )}
            </FieldMic>
          </E>
          </>)}
          </>)}
          {receipt && (
            <>
              <E full>
                <FieldMic target="supplier" field={t('stock.doc.field.counterparty')} options={counterparties} onPick={(counterpartyId) => patch({ counterpartyId })}>
                  {(mic) => (
                    <>
                  <RefPicker
                    label={t('stock.doc.field.counterparty')}
                    value={form.counterpartyId}
                    onChange={(counterpartyId) => patch({ counterpartyId: counterpartyId ?? '' })}
                    options={refOptions(counterparties)}
                    error={err('counterpartyId')}
                    optional
                    trailing={mic.button}
                    /* REQ-965: the word of this field does not change with the picker: the optional
                       counterparty keeps the word of the plain list of the day ("None"), the word that
                       says that nothing is chosen here. The empty state of the picker is REQ-959's. */
                    placeholder={t('stock.doc.pickNone')}
                    data-testid="stock-picker-counterparty"
                  />
                      {mic.block}
                    </>
                  )}
                </FieldMic>
              </E>
              <E full>
                <Field label={t('stock.doc.field.supplierRef')} error={err('supplierRef')} optional>
                  <input type="text" value={form.supplierRef} onChange={(e) => patch({ supplierRef: e.target.value })} />
                </Field>
              </E>
              <E full>
                <DateField label={t('stock.doc.field.receivedOn')} error={err('receivedOn')} optional value={form.receivedOn} onChange={(receivedOn) => patch({ receivedOn })} />
              </E>
            </>
          )}
          {form.kind === 'write_off' && (
            <E full>
              <Select
                label={t('stock.doc.field.reasonCode')}
                value={form.reasonCode}
                onChange={(reasonCode) => patch({ reasonCode })}
                options={WRITE_OFF_REASONS.map((r) => ({ value: r, label: t(`stock.doc.writeOffReason.${r}`) }))}
                placeholder={t('stock.doc.pick')}
                error={err('reasonCode')}
              />
            </E>
          )}
          {!receipt && !two && !opening && (
            <E full>
              <Field label={t('stock.doc.field.reasonText')} error={err('reasonText')} optional={form.reasonCode !== 'other'}>
                <textarea rows={2} value={form.reasonText} onChange={(e) => patch({ reasonText: e.target.value })} />
              </Field>
            </E>
          )}
          <E full>
            <NoteMic field={t('stock.doc.field.note')} value={form.note} max={TEXT_MAX} onChange={(note) => patch({ note })}>
              {(mic) => (
                <>
                  <Field label={t('stock.doc.field.note')} error={err('note')} optional trailing={<span className="lf-trail">{mic.button}</span>}>
                    <textarea rows={2} value={form.note} onChange={(e) => patch({ note: e.target.value })} />
                  </Field>
                  {mic.block}
                </>
              )}
            </NoteMic>
          </E>
          {opening && (
            <>
              <E full>
                <Field label={t('stock.doc.field.externalRefSystem')} error={err('externalRefSystem')} optional mono>
                  <input type="text" value={form.externalRefSystem} onChange={(e) => patch({ externalRefSystem: e.target.value })} />
                </Field>
              </E>
              <E full>
                <Field label={t('stock.doc.field.externalRefId')} hint={t('stock.doc.field.externalRefHint')} error={err('externalRefId')} optional mono>
                  <input type="text" value={form.externalRefId} onChange={(e) => patch({ externalRefId: e.target.value })} />
                </Field>
              </E>
            </>
          )}
        </DocFields>
      </DocCard>
      <LinesEditor kind={form.kind} lines={form.lines} errors={errors} onChange={(lines) => patch({ lines })} showErrors={attempted} importer={importer} negativeBalanceLines={negativeBalanceLines} focusRequest={focusRequest ?? undefined} onLineCount={setLineCount} />
    </>
  )
}

/** Navigates to the saved document (used by the new-document page). */
export function useOpenDocument() {
  const navigate = useNavigate()
  return (saved: StockDocument) => navigate(`/admin/stock/documents/${encodeURIComponent(saved.id)}`)
}
