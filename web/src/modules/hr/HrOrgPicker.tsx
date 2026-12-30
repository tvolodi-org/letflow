/** HrOrgPicker — the unit and the position fields of the HR screens (REQ-971): the shared search-and-choose
 *  picker (`RefPicker`) with what the HR screens have in common.
 *
 *  A unit reads `CODE – Name` and carries its parents on a second line; a position reads the name first and
 *  the code small (rule 17 of the design system). The list is the one the screen has already read.
 *
 *  An empty list says so and links to the screen that creates the record, only for a person who holds the
 *  atom that creates it. A list that loads or failed to load is not an empty list (`ready` is false then). */
import { useIntl } from 'react-intl'
import { Link } from 'react-router-dom'
import { useAccess } from '@/auth/access'
import { RefPicker } from '@/components/ui/RefPicker'
import type { HrOrgOption } from '@/hooks/useHrOrgOptions'

const KINDS = {
  unit: {
    display: 'codeName' as const,
    atom: 'OrgStructureWrite',
    route: '/admin/org/units',
    empty: 'hr.org.noUnits',
    link: 'hr.org.addUnit',
  },
  position: {
    display: 'name' as const,
    atom: 'OrgEmployeesWrite',
    route: '/admin/org/positions',
    empty: 'hr.org.noPositions',
    link: 'hr.org.addPosition',
  },
}

export interface HrOrgPickerProps {
  kind: 'unit' | 'position'
  /** The name of the field; it is the test id of the picker too. */
  name: string
  label: string
  /** The id of the chosen record; '' when nothing is chosen. */
  value: string
  onChange: (value: string) => void
  /** The records the screen offers. */
  options: HrOrgOption[]
  /** The read of the list has answered: only then an empty list is an empty list. */
  ready: boolean
  /** The word of the empty choice, for a field that may be empty and offers it in the list. */
  emptyChoice?: string
  /** A position field of a screen that offers the positions of the chosen unit, while no unit is chosen. */
  needsUnit?: boolean
  required?: boolean
  error?: string
  disabled?: boolean
}

export function HrOrgPicker(props: HrOrgPickerProps) {
  const intl = useIntl()
  const t = (id: string) => intl.formatMessage({ id })
  const kind = KINDS[props.kind]
  const mayCreate = useAccess().can(kind.atom)
  const locked = props.needsUnit === true
  const options = props.options.map((o) => ({
    value: o.id,
    name: o.name ?? '',
    code: o.code,
    parents: o.parents,
  }))
  if (props.emptyChoice !== undefined) options.unshift({ value: '', name: props.emptyChoice, code: undefined, parents: undefined })
  return (
    <RefPicker
      name={props.name}
      data-testid={props.name}
      label={props.label}
      value={props.value === '' && props.emptyChoice === undefined ? null : props.value}
      onChange={(value) => props.onChange(value ?? '')}
      options={options}
      display={kind.display}
      required={props.required}
      error={props.error}
      hint={locked ? t('hr.org.chooseUnitFirst') : undefined}
      disabled={props.disabled || locked}
      width="m"
      emptyState={
        props.ready && !props.disabled && !locked
          ? { text: t(kind.empty), link: mayCreate ? <Link to={kind.route}>{t(kind.link)}</Link> : undefined }
          : undefined
      }
    />
  )
}
