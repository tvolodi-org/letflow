// @vitest-environment node
/**
 * handMadeFields - platform design rules 1 and 22(i) (letflow-design/platform/NOTES.md): an input field is the shared
 * `Field`, `Select`, `Checkbox` (or another shared control), not a hand-made `<input>`, `<select>` or `<textarea>`.
 * The fields still made by hand are listed below, file by file, and the list only goes down (T-5431):
 *   - a new file with a hand-made field, or a higher number in a listed file, fails;
 *   - a lower number fails too, until it is written down here (so the gain cannot be spent again).
 *
 * Counted: every `input`, `select` and `textarea` element of a `.tsx` file of web/src that does not stand inside a
 * `<Field>`; `type="hidden"` is no field. Not scanned: tests and the dev harness. A `reason` marks what is made by
 * hand on purpose; a file without one still waits for its conversion.
 */
import { describe, it, expect } from 'vitest'
import { readFileSync, readdirSync } from 'node:fs'
import path from 'node:path'
import ts from 'typescript'

const SRC_ROOT = path.resolve(__dirname, '..')

const HAND_MADE: Record<string, { count: number; reason?: string }> = {
  'auth/CompanyNotFound.tsx': { count: 1 },
  'components/admin/PrintLayoutEditor.tsx': { count: 3 },
  'components/canvas/ConditionDialog.tsx': { count: 1 },
  'components/entities/EntityFilterBuilder.tsx': { count: 3 },
  'components/entities/EntityViewBar.tsx': { count: 3 },
  'components/forms/DynamicFormRenderer.tsx': { count: 6 },
  'components/forms/FieldFactory.tsx': { count: 6 },
  'components/forms/widgets/localizedText.tsx': { count: 1 },
  'components/forms/widgets/maskedInput.tsx': { count: 1 },
  'components/forms/widgets/richTextLite.tsx': { count: 1, reason: 'special editor on purpose: a text area with its own formatting bar' },
  'components/forms/widgets/searchableSelect.tsx': { count: 2, reason: 'special editor on purpose: a combobox with its own list' },
  'components/forms/widgets/slider.tsx': { count: 1, reason: 'special editor on purpose: a range slider has no box of a field' },
  'components/instances/AttachmentPanel.tsx': { count: 2 },
  'components/instances/CancelInstanceDialog.tsx': { count: 1 },
  // T-5459: the filter of the event history uses the shared `Select`, so the panel has no hand-made
  // field of its own any more.
  'components/instances/EventHistoryPanel.tsx': { count: 0 },
  'components/instances/InstanceReplay.tsx': { count: 1 },
  'components/instances/RebindPinDialog.tsx': { count: 2 },
  'components/layout/NavSearch.tsx': { count: 1 },
  'components/layout/ReportProblemDialog.tsx': { count: 1 },
  'components/processBindings/ProcessBindingBlock.tsx': { count: 1 },
  'components/solution-packs/UpdateReviewGroupList.tsx': { count: 2 },
  'components/ui/Checkbox.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/ConflictResolver.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/DateField.tsx': { count: 2, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/DropZone.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/JsonEditor.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/PaginationControls.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/PhotoUploadPicker.tsx': { count: 2, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/TypePicker.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/doc/LayoutPicker.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/lines/ItemPicker.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/lines/LFLinesEditor.tsx': { count: 2, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'components/ui/registry/RegistryList.tsx': { count: 1, reason: 'the shared control itself: it is what a screen uses instead of a hand-made field' },
  'modules/assets/documents/AssetLinesEditor.tsx': { count: 1 },
  'modules/assets/documents/KindChangeLinesEditor.tsx': { count: 2 },
  'modules/assets/documents/OpeningLinesEditor.tsx': { count: 2 },
  'modules/exam/ExamBuilderFields.tsx': { count: 4 },
  'modules/exam/ExamGradingAnswerPage.tsx': { count: 1 },
  'modules/exam/ExamGradingListPage.tsx': { count: 1 },
  'modules/exam/ExamSessionPage.tsx': { count: 2 },
  'modules/exam/QuestionBankPage.tsx': { count: 1 },
  'modules/exam/QuestionEditorPage.tsx': { count: 9 },
  'modules/procurement/PurchaseRequestForm.tsx': { count: 2 },
  'modules/stock/conclusions/ConclusionAttachmentsPanel.tsx': { count: 1 },
  'modules/stock/documents/LinesEditor.tsx': { count: 2 },
  'pages/LoginPage.tsx': { count: 2 },
  'pages/admin/AppearanceSettingsPage.tsx': { count: 1 },
  'pages/admin/PrintTemplatesPage.tsx': { count: 3 },
  'pages/admin/moduleLifecycle/ModuleUninstallPage.tsx': { count: 3 },
  'pages/admin/modules/ProcessModulesPage.tsx': { count: 1 },
  'pages/admin/onboarding/OnboardingResultPage.tsx': { count: 1 },
  'pages/admin/onboarding/RegisterTenantPage.tsx': { count: 5 },
  'pages/admin/platform-migrations/PlatformMigrationConsolePage.tsx': { count: 5 },
  'pages/admin/services/ServicesPage.tsx': { count: 17 },
  'pages/admin/tenants/EditTenantPage.tsx': { count: 3 },
  'pages/definitions/DefinitionEditorPage.tsx': { count: 3 },
  'pages/definitions/DefinitionListPage.tsx': { count: 6 },
  'pages/definitions/DefinitionRollbackPage.tsx': { count: 3 },
  'pages/dlq/DlqPage.tsx': { count: 3 },
  'pages/dlq/WebhooksPage.tsx': { count: 3 },
  'pages/entities/EntityListBrowserPage.tsx': { count: 3 },
  'pages/entities/ReportBuilderPage.tsx': { count: 8 },
  'pages/instances/InstanceBoardPage.tsx': { count: 6 },
  'pages/promotions/PromotionReviewListPage.tsx': { count: 2 },
  'pages/solution-packs/SolutionPackOverridesPage.tsx': { count: 5 },
  'pages/solution-packs/SolutionPackUpdateLauncherPage.tsx': { count: 1 },
}

const CONTROLS = new Set(['input', 'select', 'textarea'])

/** The number of hand-made fields in the source of one `.tsx` file. */
export function countHandMade(source: string): number {
  const file = ts.createSourceFile('file.tsx', source, ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX)
  let count = 0
  const visit = (node: ts.Node, inField: boolean): void => {
    const open = ts.isJsxElement(node) ? node.openingElement : ts.isJsxSelfClosingElement(node) ? node : null
    const name = open?.tagName.getText(file)
    if (open && name && CONTROLS.has(name) && !inField) {
      const hidden = open.attributes.properties.some(
        (a) => ts.isJsxAttribute(a) && a.name.getText(file) === 'type' && a.initializer?.getText(file) === '"hidden"',
      )
      if (!hidden) count += 1
    }
    ts.forEachChild(node, (child) => visit(child, inField || name === 'Field'))
  }
  visit(file, false)
  return count
}

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const full = path.join(dir, entry.name)
    if (entry.isDirectory()) return entry.name === '__tests__' || entry.name === 'dev' ? [] : sourceFiles(full)
    return entry.name.endsWith('.tsx') && !/\.(test|spec)\.tsx$/.test(entry.name) ? [full] : []
  })
}

/** One line for every file whose number differs from the list: what to do about it. */
export function differences(found: Record<string, number>, listed: Record<string, { count: number }>): string[] {
  const names = [...new Set([...Object.keys(found), ...Object.keys(listed)])].sort()
  return names.flatMap((name) => {
    const now = found[name] ?? 0
    const was = listed[name]?.count ?? 0
    if (now > was) return [`${name}: ${now} hand-made field(s), the list allows ${was}. Use the shared Field, Select or Checkbox.`]
    if (now < was) return [`${name}: ${now} hand-made field(s), the list says ${was}. Write the lower number down (remove the row at 0).`]
    return []
  })
}

function scanTree(): Record<string, number> {
  const found: Record<string, number> = {}
  for (const file of sourceFiles(SRC_ROOT)) {
    const n = countHandMade(readFileSync(file, 'utf-8'))
    if (n > 0) found[path.relative(SRC_ROOT, file).split(path.sep).join('/')] = n
  }
  return found
}

describe('rules 1 and 22(i) - the number of hand-made fields only goes down', () => {
  it('every file of web/src matches its listed number', () => {
    expect(sourceFiles(SRC_ROOT).length).toBeGreaterThan(100)
    expect(differences(scanTree(), HAND_MADE)).toEqual([])
  }, 60_000)

  it('the Groups screens make no field by hand', () => {
    for (const name of ['pages/admin/GroupsPage.tsx', 'pages/admin/GroupRoleBinding.tsx']) {
      expect(countHandMade(readFileSync(path.join(SRC_ROOT, name), 'utf-8')), name).toBe(0)
    }
  })

  it('the Users screens make no field by hand', () => {
    for (const name of ['pages/admin/UsersPage.tsx', 'pages/admin/UserDetailPage.tsx', 'components/admin/users/DeactivateUserDialog.tsx']) {
      expect(countHandMade(readFileSync(path.join(SRC_ROOT, name), 'utf-8')), name).toBe(0)
    }
  })

  it('the Tokens and the notification templates screens make no field by hand (T-5433)', () => {
    for (const name of ['pages/admin/TokensPage.tsx', 'pages/admin/NotificationTemplatesPage.tsx']) {
      expect(countHandMade(readFileSync(path.join(SRC_ROOT, name), 'utf-8')), name).toBe(0)
    }
  })
})

describe('the check itself', () => {
  it('counts a hand-made field, and not one inside Field or a hidden one', () => {
    expect(countHandMade('const a = <div><input value={v} /><select></select><textarea /></div>')).toBe(3)
    expect(countHandMade('const a = <Field label="x"><input value={v} /></Field>')).toBe(0)
    expect(countHandMade('const a = <input type="hidden" />')).toBe(0)
    expect(countHandMade('const a = <input type="checkbox" />')).toBe(1)
    expect(countHandMade('// <input />\nconst a = "<input />"')).toBe(0)
  })

  it('fails a new file, a higher number and a lower number that is not written down', () => {
    expect(differences({ 'a.tsx': 1 }, {})).toHaveLength(1)
    expect(differences({ 'a.tsx': 2 }, { 'a.tsx': { count: 1 } })).toHaveLength(1)
    expect(differences({ 'a.tsx': 1 }, { 'a.tsx': { count: 2 } })).toHaveLength(1)
    expect(differences({}, { 'a.tsx': { count: 1 } })).toHaveLength(1)
    expect(differences({ 'a.tsx': 1 }, { 'a.tsx': { count: 1 } })).toEqual([])
  })
})
