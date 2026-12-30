# Form components (`web/src/components/ui/`)

Classes come from the generated `web/src/styles/components.css`; the components hold no colour, size or
font value and no inline style. Props follow `platform/NOTES.md` section 2 of the design repo.
Strings the components own (optional, unsaved changes, saving) come from `uiMessages.ts` in en, ru, kk;
pass `locale` to force one.

## Button (`Button.tsx`)
`variant` primary | secondary | danger | ghost; `size` sm | md | lg (compatibility: `sm` = design `s`,
`md`/`lg` = design `m`; `s`/`m` also accepted); `icon`; `iconOnly` + `label` (the label becomes the
accessible name); `loading` (text kept, `is-loading`, `aria-busy`, disabled); `disabled`; `pressed`
(`aria-pressed` and `is-pressed`). All previous props (`title`, `data-testid`, `onClick`) still work.
`is-pressed` has no rule in the design CSS; `base.css` gives it `paper-sunken` and `line-strong`.

## Field (`Field.tsx`)
`<Field label hint error optional required permanent width="s|m|l" readOnly disabled leadingIcon mono hideLabel><input/></Field>`.
Field gives its single child the `id`, `aria-invalid` and `aria-describedby` (hint or error). An error
replaces the hint. `readOnly` draws the dashed box. Keyboard: normal tab order, label click focuses.
`required` is the mark of a required field (the rule below). `permanent` says under the control that the
value cannot be changed after saving.

## Locked fields (T-5396)
A locked (disabled) field keeps its value readable: normal ink on a quiet box (`web/src/styles/base.css`), never
opacity, and an empty one shows no placeholder or example text.

## Required fields of a form (REQ-961)
The mark of a required field (`web/src/components/ui/Field.tsx::Field`): the label carries a `*` right
after the label text (a span with `aria-hidden="true"` and the class `lf-label__req`; the style is in
`base.css`, it takes the tokens of the mark of the optional field) and the control the Field clones
carries `aria-required="true"`. Beside the star a `sr-only` span holds the word of the required state
(`web/src/components/ui/formMessages.ts::formMessages`: en `required`, ru `обязательно`, kk `міндетті`),
so a screen reader hears "Code, required" while the page shows "Code *". The prop is opt-in: a field that
does not pass it draws no mark and carries no `aria-required`.

The rest of the rule belongs to the form, not to the Field
(`web/src/components/ui/formRequired.ts::useFormRequired` holds the list of the fields the form declares
— the name, the label and whether the server refuses the record without it — and answers three questions:
which fields are missing a value, which of them is the first wrong one and how many fields the form
declares):

- the word `optional` belongs to an optional field exactly while the form holds more required fields than
  optional ones; a required field never carries it;
- the error of a field stands next to it and reads "<the label of the field>: <the reason>" — one template,
  so no field of any form needs a string of its own;
- a form of more than five fields draws `web/src/components/ui/FormErrorSummary.tsx::FormErrorSummary` at
  its top (`role="alert"`): one entry per wrong field, each entry moving the focus to the control of its
  own field;
- the Save is never inert: a press on a form whose required field is empty writes nothing, moves the focus
  to the first wrong field, shows the error of that field and draws the summary.

## Select (`Select.tsx`)
`<Select label options={[{value,label,disabled?}]} value onChange(value) placeholder />`; takes the Field props.
Native `<select>`, so arrow keys and type-ahead are the browser's.

## Checkbox, Radio, Switch (`Checkbox.tsx`)
`label`, `checked`, `onChange(checked)`, `disabled`, `name`, `value`. Space toggles. Switch is a checkbox with
`role="switch"`. Radios sharing a `name` move with the arrow keys.

## FormSection, FormRow, FormActions (`FormSection.tsx`)
`FormSection title` groups rows; `FormRow` lays fields side by side and wraps. `FormActions primary secondary
dirty saving`: `dirty` true shows "Unsaved changes", false "No unsaved changes", undefined hides the hint;
`saving` shows "Saving…" instead (pass `loading` to the primary Button yourself).
