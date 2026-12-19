# Reference dictionaries: the picker and the settings screen (slice 2 of 3)

Task T-4774 (QA report SR-16, owner D-283/D-284). Business-process rows: `BP-PLATFORM-68` (the API,
slice 1) and `BP-PLATFORM-69` (this slice). Read at the trunk of the day the page was written
(`origin/main` after merge #5829) and re-read at the trunk of round 4 of this task (`origin/main`
after merge #5825, the HR employee card).

## The settings screen

- Route `/admin/dictionaries`, menu group "Tenant administration", entry "Dictionaries"
  (ru "Справочники", kk "Анықтамалықтар"), permission `TenantSettingsManage`.
- List and detail (`ListDetail`): the list holds the four dictionaries (`countries`,
  `legal_document_types`, `state_organizations`, `education_levels`); the detail holds the values of
  the chosen one, hidden values included (`GET ...?all=true`).
- System values (origin `system`) are read-only: no rename, no hide, and a note says why.
- A tenant value is added (code and the names in kk, ru, en), renamed, hidden and shown again.
  Nothing is deleted: a hidden value stays in the table and stays readable by code.
- Refusals: a duplicate or malformed code is shown under the code field; a system value or any
  other refusal is a banner; a 403 is one uniform sentence. The hint of the code field and the
  refusal of a malformed code both name the rule of the server: the code starts with a letter or a
  digit, then letters, digits, `-` or `_`, 1–32 characters.
- The add form is the system's form: a titled group (`FormSection`), the fields in one row
  (`FormRow`), the action under them (`FormActions`).
- The rename row of a value holds the three name fields, and every one of them carries its
  VISIBLE label (the name of the language, as the add form names it): the cell of the table holds
  three fields, so a hidden label would leave the user guessing which name goes into which
  language. The fields are narrow (`width="s"`, the width of a field in a table cell) and stand in
  a column, so the cell does not squeeze the other columns of the table.
- A preview picker at the bottom of the detail shows how the dictionary appears in a form.
- No request carries a tenant identifier; the query cache keys start with the session tenant.

## The DictionaryPicker component

`web/src/components/ui/DictionaryPicker.tsx`

| Prop | Meaning |
|---|---|
| `dictionary` | one of the four dictionary names |
| `value` / `onChange` | the value CODE (never the name); `onChange(null)` on clear |
| `label`, `hint`, `error`, `optional`, `disabled`, `width` | as `Field` |
| `allowUnmatched` | a stored value that matches no code is shown as `unmatched: <text>` (the HR card migration) |

- Search: by name in any of the three languages, or by code. The list is the system's reference
  popup (`lf-ref-pop`): one listbox with the rows of the system (`lf-ref-opt`, the row the arrows
  moved to marked), in a portal, never clipped.
- A chosen value is shown as the system shows a reference: `CODE – Name`, the name in the UI
  language (kk, ru, en; English when a language has none).
- The field is a search field: focusing it clears the shown value and the typed term replaces it.
- A value that was hidden later is read by code and shown with the mark "hidden".
- An empty result says "Nothing found for this search."
- Keyboard: ArrowDown/ArrowUp move, Enter picks, Escape closes; the clear action (the shared
  small icon button) resets the value.

## Not in this slice

The "Used by" panel (slice 3) and the HR card fields (the task that follows this one).

## Slice 3: the "Used by" panel (T-4788)

- A module manifest says which of its fields hold a dictionary value with the optional key
  `dictionary_fields`: `[%{entity_type: "employee", field: "citizenship", dictionary: "countries"}]`.
  `Catalog.validate/2` rule 21 checks it: the `entity_type` is one of `manages_entity_types`, the
  `dictionary` is one of `Letflow.Dictionaries.names/0`; an unknown code is `{:unknown_dictionary, code}`.
  The key is not part of the manifest hash.
- `GET /api/v1/dictionaries/usage/:dictionary` (permission `TenantSettingsManage`, tenant-wide, 404 for
  an unknown dictionary) answers `{"fields": [{"module", "entity_type", "field"}], "countries": [code]}`.
  It reads the compiled manifests and the seed only, so no tenant data and no tenant identifier is involved.
  `countries` holds the codes of the system values for the `countries` dictionary and `[]` for the others.
- The detail of the settings screen shows the panel "Used by" under the values: the fields as a table,
  or "Not used by any module yet."; a load error shows the retry state, never the "not used" text.
