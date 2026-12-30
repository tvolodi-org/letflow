/** HrEmployeeForm — the fields of the employee card (HR slice H1, build row W2; BP-HR-03).
 *
 *  The form is one component for two screens: the create screen (the org employee and its card in one server
 *  write, so the form also names the unit and the position of the employee) and the change of a card (the org
 *  keys belong to the org employee and are refused by the server, so the change form leaves them out).
 *
 *  The fields are the personal sheet of the card (design `docs/bp/hr/h1-module-shell.md` section 4.2): surname,
 *  name, patronymic, gender and status are required, the rest is optional. The server owns every rule (the IIN of
 *  12 digits, the dates, the enum values): the form refuses nothing of its own, it shows the refusal of the server
 *  under the field that caused it.
 *
 *  T-5085 (SR-19): four fields of the sheet are picked from the platform dictionaries (the citizenship, the kind
 *  of the identity document, its issuer and the education). The card stores the CODE of the value in the same text
 *  column as before; the picker shows the name of the code in the language of the screen.
 *
 *  Invented people only: the screen never carries a name of a real person (D-261). */
import { useState } from 'react'
import { useIntl } from 'react-intl'
import { Checkbox } from '@/components/ui/Checkbox'
import { DateField } from '@/components/ui/DateField'
import { DictionaryPicker } from '@/components/ui/DictionaryPicker'
import { Field } from '@/components/ui/Field'
import { FormRow, FormSection } from '@/components/ui/FormSection'
import { Select } from '@/components/ui/Select'
import type { HrOrgOption } from '@/hooks/useHrOrgOptions'
import { HrOrgPicker } from './HrOrgPicker'

/** The values of the form: the card fields, a text or a flag. */
export type HrEmployeeValues = Record<string, string | boolean>

type Kind = 'text' | 'date' | 'bool' | 'gender' | 'status' | 'dictionary'

export interface HrFieldSpec {
  key: string
  kind: Kind
  /** The server refuses a card without these four. */
  required?: boolean
  /** The IIN and the identity document number are numbers: they are shown in the mono style. */
  mono?: boolean
  /** The text bound of the input (1000 without one; the server has the last word: it counts characters
   *  for the personal e-mail, the bank and the account). */
  maxLength?: number
  /** The dictionary of a field of the kind `dictionary` (the platform's reference dictionaries, T-5085). */
  dictionary?: string
}

/** The fields of the card, in the order of the personal sheet. */
export const HR_CARD_FIELDS: HrFieldSpec[] = [
  { key: 'surname', kind: 'text', required: true },
  { key: 'name', kind: 'text', required: true },
  { key: 'patronymic', kind: 'text' },
  { key: 'gender', kind: 'gender', required: true },
  { key: 'birth_date', kind: 'date' },
  { key: 'birth_place', kind: 'text' },
  // The four fields the platform dictionaries serve (T-5085, SR-19): the card stores the CODE of the value
  // and the picker shows its name in the language of the screen.
  { key: 'citizenship', kind: 'dictionary', dictionary: 'countries' },
  { key: 'status', kind: 'status', required: true },
  { key: 'id_doc_kind', kind: 'dictionary', dictionary: 'legal_document_types' },
  { key: 'id_doc_number', kind: 'text', mono: true },
  { key: 'id_doc_issuer', kind: 'dictionary', dictionary: 'state_organizations' },
  { key: 'id_doc_issue_date', kind: 'date' },
  { key: 'iin', kind: 'text', mono: true },
  { key: 'registration_address', kind: 'text' },
  { key: 'residence_address', kind: 'text' },
  // The contract facts of the employee (T-5357): read by the same readers as the address and the IIN.
  { key: 'personal_email', kind: 'text', maxLength: 254 },
  { key: 'bank_name', kind: 'text', maxLength: 200 },
  { key: 'bank_bik', kind: 'text', mono: true, maxLength: 11 },
  { key: 'bank_account', kind: 'text', mono: true, maxLength: 64 },
  { key: 'family_data', kind: 'text' },
  { key: 'education', kind: 'dictionary', dictionary: 'education_levels' },
  { key: 'pensioner', kind: 'bool' },
  { key: 'disability', kind: 'bool' },
]

/** The groups of the card, in view and in edit (design T-5359, screen 1): each inner list is one row. */
export const HR_CARD_GROUPS: { id: string; rows: string[][] }[] = [
  {
    id: 'person',
    rows: [
      ['surname', 'name', 'patronymic'],
      ['gender', 'birth_date', 'birth_place'],
      ['citizenship'],
      ['status'],
    ],
  },
  {
    id: 'identity',
    rows: [['id_doc_kind', 'id_doc_number'], ['id_doc_issuer', 'id_doc_issue_date'], ['iin']],
  },
  { id: 'contacts', rows: [['registration_address'], ['residence_address'], ['personal_email']] },
  { id: 'bank', rows: [['bank_name', 'bank_bik', 'bank_account']] },
  { id: 'other', rows: [['family_data'], ['education'], ['pensioner', 'disability']] },
]

/** The field of the card with this key (every key of the groups is one). */
export function hrFieldByKey(key: string): HrFieldSpec {
  const field = HR_CARD_FIELDS.find(f => f.key === key)
  if (!field) throw new Error(`unknown card field ${key}`)
  return field
}

export interface HrEmployeeFormProps {
  values: HrEmployeeValues
  onChange: (key: string, value: string | boolean) => void
  /** The units and the positions of the tenant (the create form names them). */
  units?: HrOrgOption[]
  positions?: HrOrgOption[]
  /** The units cannot be read: the form then says so instead of offering an empty picker. */
  unitsUnavailable?: boolean
  /** The positions cannot be read: the form then says so instead of offering an empty picker. */
  positionsUnavailable?: boolean
  /** The reads of the units and of the positions have not answered yet. */
  orgLoading?: boolean
  /** The create form names the unit and the position; the change form does not (the server refuses them). */
  withOrg?: boolean
  /** The refusal of the server under a field: the key of the field and the sentence under it. */
  errors?: Record<string, string>
  disabled?: boolean
}

/** The value of a field as the form holds it. */
export function hrValue(values: HrEmployeeValues, key: string): string | boolean {
  const value = values[key]
  return value === undefined || value === null ? '' : value
}

/** The shape of an e-mail address as the server checks it; an empty value is allowed. */
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/

export default function HrEmployeeForm(props: HrEmployeeFormProps) {
  const intl = useIntl()
  const t = (id: string, values?: Record<string, string | number>) => intl.formatMessage({ id }, values)
  const { values, onChange, units = [], positions = [], unitsUnavailable, positionsUnavailable, orgLoading, withOrg, errors, disabled } =
    props

  const genderOptions = [
    { value: 'female', label: t('hr.card.gender.female') },
    { value: 'male', label: t('hr.card.gender.male') },
  ]
  const statusOptions = [
    { value: 'candidate', label: t('hr.card.status.candidate') },
    { value: 'working', label: t('hr.card.status.working') },
    { value: 'dismissed', label: t('hr.card.status.dismissed') },
  ]

  // The e-mail is trimmed as it is written; its shape is said after the officer leaves the field.
  const [emailLeft, setEmailLeft] = useState(false)
  const emailValue = String(values.personal_email ?? '')
  const emailRefused = emailLeft && emailValue !== '' && !EMAIL.test(emailValue)
  const errorOf = (key: string): string | undefined =>
    key === 'personal_email' && emailRefused ? t('hr.card.error.emailFormat') : errors?.[key]

  // A retired unit or position is not offered: the server refuses it (`unit_inactive`, `position_inactive`).
  // The card of an employee still names the retired unit it belongs to (the list of the units is whole).
  const activeUnits = units.filter(u => u.active)
  // The positions of the chosen unit only: a position of another unit is refused by the server
  // (`position_not_in_unit`). A list of positions that does not name its unit is shown whole (the read of the
  // screen may not carry the field); the refusal then has its own sentence.
  const chosenUnit = String(hrValue(values, 'org_unit_id'))
  const positionsWithUnit = positions.filter(p => p.unitId !== undefined)
  const activePositions = positionsWithUnit.length > 0 ? positionsWithUnit : positions
  const positionOptions = activePositions.filter(
    p => p.active && (chosenUnit === '' || p.unitId === undefined || p.unitId === chosenUnit),
  )

  const renderField = (field: HrFieldSpec) => {
    // The four fields the server insists on carry the marker of a required field (the convention of the task
    // form, `TaskDetail.tsx`); every other field of the sheet is optional and carries no marker.
    const label = field.required ? `${t(`hr.card.field.${field.key}`)} *` : t(`hr.card.field.${field.key}`)
    const error = errorOf(field.key)
    const value = hrValue(values, field.key)

    if (field.kind === 'bool') {
      return (
        <div key={field.key}>
          <Checkbox
            name={field.key}
            label={label}
            checked={value === true}
            onChange={checked => onChange(field.key, checked)}
            disabled={disabled}
          />
          {error && <div className="lf-error">{error}</div>}
        </div>
      )
    }

    if (field.kind === 'gender' || field.kind === 'status') {
      // The empty value of an enum field is shown as empty: a select without a placeholder draws its first
      // option (the browser shows "Female" while the form holds nothing), so a field that looks filled is
      // a field the form has not got (gui_review of T-4410).
      const placeholder = field.kind === 'gender' ? t('hr.card.chooseGender') : t('hr.card.chooseStatus')
      return (
        <Select
          key={field.key}
          name={`hr-${field.key}`}
          label={label}
          error={error}
          value={String(value)}
          options={field.kind === 'gender' ? genderOptions : statusOptions}
          placeholder={placeholder}
          onChange={v => onChange(field.key, v)}
          width="m"
          disabled={disabled}
        />
      )
    }

    if (field.kind === 'date') {
      return (
        <DateField
          key={field.key}
          label={label}
          value={String(value)}
          onChange={v => onChange(field.key, v)}
          error={error}
          disabled={disabled}
        />
      )
    }

    if (field.kind === 'dictionary' && field.dictionary) {
      // The card stores the CODE of the value of the dictionary (the server writes the same text column
      // as before: no migration, no new route); the picker shows the name of the code in the language of
      // the screen. An old free-text value that matches no code stays as it is and is marked as
      // unmatched: nothing is rewritten silently (the officer replaces it with a value of the list).
      return (
        <DictionaryPicker
          key={field.key}
          dictionary={field.dictionary}
          label={label}
          value={typeof value === 'string' ? value : ''}
          onChange={code => onChange(field.key, code ?? '')}
          error={error}
          width="m"
          disabled={disabled}
          allowUnmatched
          data-testid={`hr-dict-${field.key}`}
        />
      )
    }

    return (
      <Field key={field.key} label={label} error={error} width="m" mono={field.mono}>
        <input
          name={field.key}
          value={String(value)}
          maxLength={field.maxLength ?? 1000}
          onChange={e =>
            onChange(field.key, field.key === 'personal_email' ? e.target.value.trim() : e.target.value)
          }
          onBlur={field.key === 'personal_email' ? () => setEmailLeft(true) : undefined}
          disabled={disabled}
        />
      </Field>
    )
  }

  return (
    <div className="lf-form">
      {withOrg && (
        <>
          {/* The personnel number of the org employee: the server requires it (`code`), the card itself does
              not carry it (the change of a card does not touch the org employee). */}
          <Field label={`${t('hr.card.field.code')} *`} error={errorOf('code')} width="m" mono>
            <input
              name="code"
              value={String(hrValue(values, 'code'))}
              maxLength={100}
              onChange={e => onChange('code', e.target.value)}
              disabled={disabled}
            />
          </Field>
          {unitsUnavailable ? (
            <p className="lf-hint" id="hr-card-units-unavailable">
              {t('hr.card.unitsUnavailable')}
            </p>
          ) : (
            <HrOrgPicker
              kind="unit"
              name="hr-org-unit"
              label={t('hr.card.field.org_unit_id')}
              required
              error={errorOf('org_unit_id')}
              value={String(hrValue(values, 'org_unit_id'))}
              options={activeUnits}
              ready={!orgLoading}
              onChange={v => onChange('org_unit_id', v)}
              disabled={disabled}
            />
          )}
          {positionsUnavailable ? (
            <p className="lf-hint" id="hr-card-positions-unavailable">
              {t('hr.card.positionsUnavailable')}
            </p>
          ) : (
            <HrOrgPicker
              kind="position"
              name="hr-org-position"
              label={t('hr.card.field.position_id')}
              error={errorOf('position_id')}
              value={String(hrValue(values, 'position_id'))}
              options={positionOptions}
              ready={!orgLoading}
              onChange={v => onChange('position_id', v)}
              disabled={disabled}
            />
          )}
        </>
      )}

      {HR_CARD_GROUPS.map(group => (
        <FormSection key={group.id} title={t(`hr.card.group.${group.id}`)}>
          {group.rows.map(row => (
            <FormRow key={row.join('-')}>{row.map(key => renderField(hrFieldByKey(key)))}</FormRow>
          ))}
        </FormSection>
      ))}
    </div>
  )
}
