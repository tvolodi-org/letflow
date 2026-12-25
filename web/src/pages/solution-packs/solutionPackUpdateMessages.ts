/** Texts of the solution-pack update screens and of the two shared components they render, per UI
 *  language (T-5193, GUI audit F31).
 *
 *  Local on purpose, like `printTemplatesMessages.ts` and `groupsMessages.ts`: the update screens
 *  had no catalogue of their own, and the words of the overrides report
 *  (`solutionOverrides.report.*`, `web/src/i18n/solutionOverridesMessages.ts`) stay where they are.
 *  The shared words of the platform (Save, Cancel, Close, Delete) are NOT here: they come from
 *  the glossary (`web/src/i18n/glossary.ts`).
 *  The kk texts are machine drafts until the owner's native check (docs/assets/i18n-gaps.md). */
import { useUiLocale, type UiLocale } from '@/i18n/uiLocaleStore'

export interface SolutionPackUpdateMessages {
  // ── the launcher screen (`/solution-packs`) ──────────────────────────────────
  launcherTitle: string
  launcherPackId: string
  launcherDocument: string
  launcherReview: string
  launcherErrorNotJson: string
  launcherErrorNotObject: string
  launcherErrorMissingVersion: string
  launcherErrorMissingDefinitions: string
  launcherErrorFailed: string
  // ── the review screen (`/solution-packs/:packId/update-review`) ───────────────
  reviewTitle: string
  reviewEmpty: string
  // ── the group list (a shared component of the review screen) ─────────────────
  groupUnchanged: string
  groupSafeToUpdate: string
  groupLocalOnly: string
  groupBothSidesConflict: string
  /** {count} is the number of the entries of the group. */
  groupNeedsDecision: string
  /** {count} is the number of the entries of the group. */
  groupAlreadyResolved: string
  resolutionKeepOurs: string
  resolutionTakeTheirs: string
  /** {artefactId} is the id of the artefact the decision is about. */
  resolutionAriaLabel: string
  /** {actor} is the operator who decided, {at} is the time of the decision. */
  attributionKeptBy: string
  attributionUnavailable: string
  attributionHeading: string
  attributionNone: string
  /** {artefactId} is the artefact, {actor} the operator, {at} the time. */
  attributionKeptAsIs: string
  /** The actor of a resolution the session does not know (the group list). */
  attributionUnknownActor: string
  /** The operator who decided, when the session has no display name (the review screen). */
  attributionUnknownOperator: string
  attributionUnknownTime: string
  // ── the apply gate (a shared component of the review screen) ─────────────────
  applyAction: string
  /** {count} is the number of the artefacts that still wait for a decision.
   *  The Russian and the Kazakh texts are number-neutral (one wording for every count), so a
   *  count of 2 does not read "2 артефактов" and the Kazakh sentence keeps its meaning. */
  applyUnresolvedOne: string
  /** {count} is the number of the artefacts that still wait for a decision. */
  applyUnresolvedOther: string
  /** {artefactType} and {artefactId} name the artefact the server refused the update for. */
  applyBlocked: string
}

export const solutionPackUpdateMessages: Record<UiLocale, SolutionPackUpdateMessages> = {
  en: {
    launcherTitle: 'Solution pack update',
    launcherPackId: 'Pack id',
    launcherDocument: 'Offered pack document',
    launcherReview: 'Review update',
    launcherErrorNotJson: 'Not valid JSON.',
    launcherErrorNotObject: 'Pack document must be a JSON object.',
    launcherErrorMissingVersion: 'Pack document is missing "version".',
    launcherErrorMissingDefinitions: 'Pack document is missing "definitions[]".',
    launcherErrorFailed: 'Failed to prepare the update review.',
    reviewTitle: 'Review pack update',
    reviewEmpty: 'Start a new review from the pack list.',
    groupUnchanged: 'Unchanged',
    groupSafeToUpdate: 'Safe to update',
    groupLocalOnly: 'Your own change',
    groupBothSidesConflict: 'Changed on both sides',
    groupNeedsDecision: 'Needs a decision ({count})',
    groupAlreadyResolved: 'Already resolved ({count})',
    resolutionKeepOurs: 'Keep ours',
    resolutionTakeTheirs: 'Take theirs',
    resolutionAriaLabel: 'Resolution for {artefactId}',
    attributionKeptBy: 'Kept by {actor} at {at}',
    attributionUnavailable:
      'Resolved by a previous decision (attribution not available — server does not return resolved_by/resolved_at yet)',
    attributionHeading: 'Kept-as-is decisions',
    attributionNone: 'None in this session.',
    attributionKeptAsIs: '{artefactId} kept as-is by {actor} at {at}',
    attributionUnknownActor: 'unknown',
    attributionUnknownOperator: 'unknown operator',
    attributionUnknownTime: 'unknown time',
    applyAction: 'Apply update',
    applyUnresolvedOne: '{count} artefact still needs a decision before this update can be applied.',
    applyUnresolvedOther: '{count} artefacts still need a decision before this update can be applied.',
    applyBlocked: 'Update blocked — {artefactType} {artefactId} still needs a decision.',
  },
  ru: {
    launcherTitle: 'Обновление пакета решений',
    launcherPackId: 'Идентификатор пакета',
    launcherDocument: 'Предлагаемый документ пакета',
    launcherReview: 'Проверить обновление',
    launcherErrorNotJson: 'Некорректный JSON.',
    launcherErrorNotObject: 'Документ пакета должен быть JSON-объектом.',
    launcherErrorMissingVersion: 'В документе пакета нет "version".',
    launcherErrorMissingDefinitions: 'В документе пакета нет "definitions[]".',
    launcherErrorFailed: 'Не удалось подготовить проверку обновления.',
    reviewTitle: 'Проверка обновления пакета',
    reviewEmpty: 'Начните новую проверку со списка пакетов.',
    groupUnchanged: 'Без изменений',
    groupSafeToUpdate: 'Безопасно обновить',
    groupLocalOnly: 'Ваше изменение',
    groupBothSidesConflict: 'Изменено с обеих сторон',
    groupNeedsDecision: 'Требует решения ({count})',
    groupAlreadyResolved: 'Уже решено ({count})',
    resolutionKeepOurs: 'Оставить своё',
    resolutionTakeTheirs: 'Принять входящее',
    resolutionAriaLabel: 'Решение по {artefactId}',
    attributionKeptBy: 'Оставлено: {actor}, {at}',
    attributionUnavailable:
      'Решено предыдущим решением (авторство недоступно — сервер ещё не возвращает resolved_by/resolved_at)',
    attributionHeading: 'Решения «оставлено как есть»',
    attributionNone: 'В этой сессии таких нет.',
    attributionKeptAsIs: '{artefactId} оставлено как есть: {actor}, {at}',
    attributionUnknownActor: 'неизвестно',
    attributionUnknownOperator: 'неизвестный оператор',
    attributionUnknownTime: 'неизвестное время',
    applyAction: 'Применить обновление',
    applyUnresolvedOne:
      'Артефактов, ещё требующих решения: {count}. Обновление можно применить после этого.',
    applyUnresolvedOther:
      'Артефактов, ещё требующих решения: {count}. Обновление можно применить после этого.',
    applyBlocked: 'Обновление заблокировано — {artefactType} {artefactId} ещё требует решения.',
  },
  kk: {
    launcherTitle: 'Шешім пакетін жаңарту',
    launcherPackId: 'Пакет идентификаторы',
    launcherDocument: 'Ұсынылған пакет құжаты',
    launcherReview: 'Жаңартуды тексеру',
    launcherErrorNotJson: 'Жарамсыз JSON.',
    launcherErrorNotObject: 'Пакет құжаты JSON объектісі болуы керек.',
    launcherErrorMissingVersion: 'Пакет құжатында "version" жоқ.',
    launcherErrorMissingDefinitions: 'Пакет құжатында "definitions[]" жоқ.',
    launcherErrorFailed: 'Жаңартуды тексеру дайындалмады.',
    reviewTitle: 'Пакет жаңартуын тексеру',
    reviewEmpty: 'Жаңа тексеруді пакеттер тізімінен бастаңыз.',
    groupUnchanged: 'Өзгермеген',
    groupSafeToUpdate: 'Қауіпсіз жаңарту',
    groupLocalOnly: 'Сіздің өзгерісіңіз',
    groupBothSidesConflict: 'Екі жақтан да өзгерген',
    groupNeedsDecision: 'Шешім қажет ({count})',
    groupAlreadyResolved: 'Шешіліп қойған ({count})',
    resolutionKeepOurs: 'Өзіміздікін қалдыру',
    resolutionTakeTheirs: 'Келетінді алу',
    resolutionAriaLabel: '{artefactId} бойынша шешім',
    attributionKeptBy: '{actor} сақтады, {at}',
    attributionUnavailable:
      'Алдыңғы шешіммен шешіліп қойған (авторлық қолжетімсіз — сервер әлі resolved_by/resolved_at қайтармайды)',
    attributionHeading: '«Өзгеріссіз қалдырылды» шешімдері',
    attributionNone: 'Осы сессияда жоқ.',
    attributionKeptAsIs: '{artefactId} өзгеріссіз қалдырылды: {actor}, {at}',
    attributionUnknownActor: 'белгісіз',
    attributionUnknownOperator: 'белгісіз оператор',
    attributionUnknownTime: 'белгісіз уақыт',
    applyAction: 'Жаңартуды қолдану',
    applyUnresolvedOne:
      'Бұл жаңартуды қолдану үшін {count} артефакт бойынша шешім қабылдау керек.',
    applyUnresolvedOther:
      'Бұл жаңартуды қолдану үшін {count} артефакт бойынша шешім қабылдау керек.',
    applyBlocked: 'Жаңарту тоқтатылды — {artefactType} {artefactId} әлі шешім қажет етеді.',
  },
}

/** Fills the `{name}` placeholders of a text of this catalogue (the pattern of `fillGroups`). */
export function fillSolutionPackUpdate(
  template: string,
  vars: Record<string, string | number>,
): string {
  return template.replace(/\{(\w+)\}/g, (_, k: string) => String(vars[k] ?? ''))
}

/** The texts of this catalogue in the current UI language (the pattern of `useGlossary`). */
export function useSolutionPackUpdateTexts(): SolutionPackUpdateMessages {
  return solutionPackUpdateMessages[useUiLocale()]
}
