# HR slice 4 design: P-2, an encrypted, masked field with a reveal log

Task T-4375, written 10 Dec 2026 by the business analyst (owner D-276: the HR build starts now, no questions to the owner; where a
source cannot be read the BA decides and marks UNVERIFIED, the PM is told afterwards). **Design only: no code, no tenant, no module
installed.** Place in the order of work: `hr-audit-2026-12.md` section 2, row 4; rule: `controls.md` section 5 and `entities.md`
rows "identity document" and "IIN". Read at origin/main on 10 Dec 2026; every pointer below was opened.

## 1. What is wanted (the rule, already decided)

`controls.md` section 5: the IIN and the identity document number are **stored encrypted**, **shown masked** (last four characters),
**revealed by an explicit action** of the Chief HR Officer, **every reveal logged** (who, when, record, field; never the value),
**exact-match search by full IIN** for the Chief HR Officer only, masking in lists, registers, change log and audit, no export.
The tenant administrator does not get the HR permission (owner D-276 answer 1: the HR permission is outside his catch-all; he may
grant it).

## 2. What exists today (read)

| Need | What exists | Gap |
|---|---|---|
| Encryption primitive | AES-256-GCM envelope in `Letflow.Secrets`: fresh 32-byte data key per value, wrapped by the master key, AAD binds tenant, namespace, name, purpose (`lib/letflow/secrets.ex:177-190`); master key from the environment `LETFLOW_SECRETS_MASTER_KEY`, 64 hex characters, refused when all-zero or all-FF (`config/runtime.exs:30-72`) | `Secrets` is a GLOBAL table of named, versioned secrets resolved by reference (`secrets.ex:1-40`); it is not a per-record field store |
| Hiding a field from a caller | restriction rows plus per-user grants; the whole value is replaced by the sentinel `:__field_redacted__` in answers and refused in filters (`lib/letflow/entities/field_policy.ex:1-24`; permission `EntitiesRestrictionsManage`, `lib/letflow/api/authorization.ex:399`) | redaction is all or nothing: no last four characters, no reveal, no encryption |
| Records are event sourced | create, update and delete events sit on a synthetic instance; history is read per record and redacted by `FieldPolicy` (`lib/letflow/entities/record_history.ex:1-24`) | whatever a write puts in `field_values` enters the immutable event payload and the history answer |
| Audit line | `Letflow.Audit.append_multi/4` / `insert_entry` in the caller's transaction; fields actor, actor kind, action, resource type and id, timestamp, before and after state, trace id, chain hash (`lib/letflow/audit.ex:200`, `lib/letflow/audit/entry.ex:30-60`) | no action for a reveal; a reveal line can carry only the field name |
| Permission outside the catch-all | `TasksWorkInScope` is not given to TENANT_ADMIN (`authorization.ex:136-140`, `:685`) | the HR permission (slice P-1) does not exist yet |

## 3. Decisions (BA, by the documents; UNVERIFIED where marked)

**D1. What is protected.** A field of an entity type can be declared **protected** (a flag in the type definition, string fields only).
HR declares two: the IIN and the identity document number (`entities.md` 1.2). No other field of the card is encrypted: names,
dates and the rest are HR-only by permission, not by encryption (`controls.md` 5, first row). The mechanism is generic (platform,
not HR code): any module may declare a protected field.

**D2. Where the key lives (no secret in the repository).** Reuse the existing deployment secret: the master key in
`LETFLOW_SECRETS_MASTER_KEY` (environment of the host, never the repository, INV-4). No new variable (a new one needs a stated
reason and there is none). Per value: a fresh data key, AES-256-GCM, wrapped by the master key, as `Secrets` does; the AAD binds
tenant id, entity type, record id, field name and a key-format version, so a ciphertext copied into another record or tenant fails to
open. A separate key for the exact-match index is derived from the master key with HKDF-SHA256 (info: purpose "protected-index",
tenant id, field name), so the index key and the encryption key are never the same bytes. Master-key rotation: not in this slice (D9).

**D3. What is stored.** In place of the plain value, `field_values` holds one object: key-format version, nonce, ciphertext, tag,
wrapped data key (with its nonce and tag), **the mask** (for example `********1234`, computed at write time from the last four
characters; fewer than 4 characters: all hidden) and **the blind index** (HMAC-SHA256 of the normalised full value with the index
key). A read never decrypts: lists, cards, registers, history and audit all show the stored mask. Only the reveal action opens the
ciphertext. (UNVERIFIED: whether `field_values` accepts a JSON object for a string-typed field; build task P2-2 reads the validator
first. If it refuses, the object is stored as a sibling field `<name>__sealed`.)

**D4. Masked display.** Last four characters visible, the rest asterisks. The same mask in lists, the card, the change log, the audit,
the order register and any print (`controls.md` 5, rows "Masking everywhere" and "Printed registers"). No order text prints the IIN.

**D5. Reveal action.** One explicit action per field and per record, never a batch, never in a list answer.
- Who: the holder of the permission named by the field's declaration. For HR this is the Chief HR Officer permission of slice P-1
  (name UNVERIFIED until P-1 merges). The tenant administrator, the Director (read-only) and any other role are refused; a caller
  without the permission, a record that does not exist and a record of another tenant all get the **same answer** (INV-5).
- Order of steps inside ONE transaction: check permission and record visibility, **write the audit line first**, then decrypt and
  return the value. If the audit line cannot be written, no value is returned.
- Log line (the existing audit table, new action name `protected_field.reveal`): actor, actor kind "user", time, resource type =
  entity type, resource id = record id, after-state carrying the **field name only**. **Never the value, never the mask.**
- Answer: the plain value in the body of that one call, `Cache-Control: no-store`, never copied into a log (the logger filter of
  `Secrets.Redaction` is defence in depth, `secrets.ex:23-30`; the new code must not log it either).
- Screen: the card shows the mask and a button "Reveal"; after the click the value shows for 30 seconds (BA decision for UAT and
  production default; a tenant setting later), then the mask returns. Reload shows the mask again.
- Refused attempts by a role without the permission are NOT written to the reveal log (it would show which record ids exist); they
  stay in the platform's ordinary refusal records (UNVERIFIED: the name of that metric; P2-3 checks).

**D6. Change log.** A write to a protected field logs the **fact** ("field changed by X at T"), not the value, not the ciphertext
(`controls.md` 5, row "Change log"). The record history answer replaces the sealed object by the marker "changed" for every caller;
`FieldPolicy` keeps working on top of it. Events are immutable, so a ciphertext written once stays in the event payload; accepted,
it is encrypted. Erasing it is not offered (owner V2 В9: no erase function for now).

**D7. Exact-match search.** For a caller who holds the reveal permission, an equality filter on a protected field (the IIN typed in
full) is translated to the blind index of the typed value; nothing else is possible. Prefix, contains, sort, group, aggregate and
join on a protected field are refused with a plain message. Any other caller filtering on it is refused as for a restricted field.
Note (S4): a 12-digit IIN has a small search space, so the blind index is only as safe as the master key; this is why it is keyed
(HMAC) and why the key never leaves the host.

**D8. Exports.** There is no HR export (`controls.md` 5). On the platform an export, even the unredacted one
(`EntitiesRecordsExportUnredacted`, `authorization.ex:393`), returns the **mask** for a protected field, never the plaintext and
never the ciphertext.

**D9. Not in this slice.** Master-key rotation and re-wrapping (the format version and the per-value wrapped key leave room for it;
a rotation task is a production-readiness item before production, flagged for the PM, not a question now); per-tenant key
hierarchy (the AAD already separates tenants); crypto-erasure. Test and demo data stay invented (`controls.md` 5, last rows): a
scenario uses an invented 12-digit pattern read from its inputs, never a real number.

## 4. The business-process rows

Two rows are added to `docs/bp/platform.json` (the capability is the platform's; the HR module is its first user). Both are
`planned`: there is no code and no test, so they cannot be `implemented`.

| Row | Title | Tasks (actor: screen / function) | Browser scenario (planned file) |
|---|---|---|---|
| BP-PLATFORM-49 | A protected field is stored encrypted and shown masked | 1. a module declares the field protected (type definition). 2. the officer types the full value on the card: the function seals it (D2, D3) and returns the mask. 3. the officer opens a list and the card: the mask only. 4. the history shows "changed", no value | `test/uat/browser/BP-PLATFORM-49-protected-field-masked.json` |
| BP-PLATFORM-50 | A protected value is revealed by a logged action and found by exact match | 1. the officer presses Reveal: permission check, audit line, decrypt, one value (D5). 2. the screen hides it after 30 s. 3. exact-match search by the full value finds one record (D7). 4. the audit shows one `protected_field.reveal` line with no value. 5. refusals: tenant administrator, Director, no credential: same answer, no line | `test/uat/browser/BP-PLATFORM-50-protected-field-reveal.json` |

Screen used: the generic record screen of the platform (`web/src/pages/entities/`; UNVERIFIED which component renders a field line,
P2-5 reads it). The HR card of H1 reuses the component, so H1 adds only a scenario for the HR labels.

### Browser scenario outlines (format: `docs/bp/uat-browser-scenario-format.md`; files are written with the screen, D-275)

Both files: `"mode": "browser"`, language `en` (a second run `ru`), viewport 1440x900, played on a **disposable acceptance tenant**
(NOT an HR tenant: none is created by this task). API steps create an invented entity type with one protected field and one record
with an invented 12-digit value read from the inputs; the cleanup removes them. Labels are looked up in the i18n catalogue when the
screen is built (none is invented here).

BP-PLATFORM-49 (actor: a user the tenant administrator gave the reveal permission in the setup step):
- U1 `open` the record list; `expect_row` the record name; `expect_not_text` the full value; `expect_text` the mask (the last four
  characters computed at run time from the input).
- U2 `open` the card; the same three checks.
- U3 `fill` a new value, `click` Save; `expect_text` the new mask; open the history; `expect_text` the "changed" marker;
  `expect_not_text` both full values.
- U4 refusal: the tenant administrator without the permission opens the card: mask, no Reveal button; an API step calls Reveal and
  gets the same answer as for a record that does not exist.

BP-PLATFORM-50:
- U1 `click` Reveal; `expect_text` the full value; `screenshot`.
- U2 poll until the mask returns (30 s plus margin); `expect_not_text` the full value.
- U3 reload; `expect_not_text` the full value.
- U4 API step: exactly one new `protected_field.reveal` audit line for this record and field (compare the count read at the start),
  actor = the officer, no value and no mask in it.
- U5 exact match: type the full value in the search, `expect_row` the record; type only the last four: no row (a prefix is not a
  search).
- U6 one unauthorized-access refusal step: tenant administrator, a user without the permission and no credential call Reveal;
  identical answers; the audit count unchanged.

## 5. Build tasks (each under about 500 lines and 15 files; order matters)

| # | Task | Files (planned) | Needs |
|---|---|---|---|
| P2-1 | Crypto module: seal, open, mask, blind index, HKDF; unit tests: wrong AAD, copy into another tenant, tampered tag, bad master key | `lib/letflow/protected_fields.ex` (name UNVERIFIED) and its test; no route, no migration | nothing |
| P2-2 | Type definition flag `protected` (string fields only); seal on create and update; mask in every read; "changed" marker in history; no value in the change log. Reads the validator first (D3 UNVERIFIED) | definition validator, `records.ex` write path, `record_history.ex`, tests, the pins that read these files | P2-1 |
| P2-3 | Reveal route + audit action `protected_field.reveal` (audit first), `Cache-Control: no-store`, one answer for hidden and absent record, cross-tenant negative test (INV-10); route-count and `platform_scope_inventory` pins; the permission named by the field declaration | router, authorization policy, tests, pins | P2-2; for HR the permission of P-1 |
| P2-4 | Exact-match filter through the blind index; refusals for prefix, sort, group, aggregate, join; export returns the mask | `entities/query` request guard, export path, tests | P2-2 |
| P2-5 | Web: masked field line with Reveal and the 30 s timer, harness fixture, screenshot matrix (1440 and 390, light and dark, en, ru, kk), the two browser scenario files, BP rows moved from `planned` when code and test exist, `docs/bp/platform.md` regenerated | `web/src/...` component, fixture, i18n, two scenario files | P2-3, P2-4 |

If P2-2 passes the size line (validator, write path, history), split it into P2-2a (flag and seal on write) and P2-2b (history and
change log) and say so in its summary. P-1 (audit slice 1) must merge before HR uses the reveal; P2-1 to P2-4 do not depend on it (a
test permission is enough).

## 6. Sources and unverified items

Opened: `lib/letflow/secrets.ex`, `config/runtime.exs`, `lib/letflow/entities/field_policy.ex`, `lib/letflow/entities/record_history.ex`,
`lib/letflow/audit.ex`, `lib/letflow/audit/entry.ex`, `lib/letflow/api/authorization.ex`, `docs/bp/hr/controls.md`, `entities.md`,
`hr-audit-2026-12.md`, `docs/bp/uat-browser-scenario-format.md`. Common practice named (citations UNVERIFIED, not opened): NIST SP
800-38D (AES-GCM, nonce rule), NIST SP 800-57 part 1 (key management, wrapping), RFC 5869 (HKDF), OWASP ASVS V6 (stored
cryptography). UNVERIFIED items: the JSON object in `field_values` (D3), the name of the HR permission (P-1), the refusal metric
(D5), the record-screen component (section 4).

For the PM, the decisions taken without the owner: D2 (master key reused, no new variable), D5 (audit line before the value;
refusals not in the reveal log; 30 s display), D7 (keyed blind index), D9 (rotation postponed as a production-readiness item).
