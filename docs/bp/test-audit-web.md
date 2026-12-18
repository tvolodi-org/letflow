# Test audit B2: product web (vitest) and mobile (flutter) tests

Owner D-259 (5 Dec 2026). Docs only, analysis only: no test was removed, merged or rewritten, no suite was run.
Product revision read: origin/main `7514510ba` (via `git -C product show/grep/ls-tree origin/main`, no clone).
Source of timings: the vitest output of the web check inside the team's own `checks-*.log` files
(`state/tasks/*/runs/checks-*.log`, the `npm run check` step of `project/scripts/lf.sh` line 1544). The task-named
`state/lab-tests-durations.json` holds the backend (ExUnit) shards and is not used here.

## 1. Size of the suite

| Item | Number | How |
|---|---|---|
| Web test files in git | 752 `*.test|spec.ts(x)` | `git ls-tree -r origin/main --name-only | grep -E '^web/.*\.(test|spec)\.(ts|tsx)$'` |
| Files vitest runs in the check | 629..634 (e2e and guards excluded) | `Test Files` line of the logs; the web package file excludes `tests/e2e/**`, `tests/guards/**` |
| Tests in them | 5 844 | sum of the `(N tests)` of file lines, median run |
| Mobile (flutter) test files | 131 under `apps/mobile/test` | `git ls-tree`; 31 in `features/stock`, 15 `bootstrap`, 13 `auth`, 12 `guards`, 12 `support` (helpers) |
| `// @vitest-environment jsdom` headers | 470 files (16 `node`) | `git grep -h "@vitest-environment" origin/main -- web/src` |
| Test files with `vi.mock(` | 349 | `git grep -l "vi.mock(" ... | grep -c test` |
| Test files building a `new QueryClient` | 133 | same method |

## 2. Where the web minutes go

Method: `state/tasks/T-4100/agg.py` (kept in the task folder, re-runnable) reads the 8 newest `checks-*.log` that
contain a full vitest run (630+ file lines each: T-4046, T-3830, T-2849, T-3710, T-3793 twice, T-3796, T-3802), takes
the per-file duration of each file line (`✓ <file> (N tests) <ms>`), and the median per file over the 8 runs.
Output: `state/tasks/T-4100/agg.out`.

- Wall time of the vitest step in those 8 runs: 443 s .. 721 s (`Duration` line); the median-per-file sum is 613 s,
  that is CPU time added over the parallel workers, not wall time.
- Vitest's own breakdown of every run: `tests 38..44%, environment 27..31%, import 23..25%, transform 2..6%, setup 1%`.
  So only about 42% of the time is test bodies; **about 55% is building the jsdom environment (about 29%) and importing
  modules (about 24%) once per file**. This is the strongest lever and it is a property of the number of files (630),
  not of the number of tests (5 844).
- 309 of 636 files (49%) take under 300 ms each and total 29 s (4.7% of the time). Merging files saves only the
  per-file overhead, which is real but is not visible in the per-file ms (the file ms is the tests part, the
  environment and import parts are outside it). UNVERIFIED: the per-file share of environment/import; vitest 5 does
  not print it per file in the default reporter.
- Concentration: top 10 files = 16.8% of the summed time, top 20 = 25.9%, top 50 = 45.1%, top 100 = 64.6%.
- By folder (files / tests / seconds): `src/modules/stock` 74 / 1034 / 176 s; `src/pages` 124 / 999 / 113 s;
  `src/components` 117 / 954 / 102 s; `src/modules/assets` 45 / 534 / 84 s; `src/modules/codes` 13 / 74 / 31 s;
  `src/modules/org` 17 s; `src/modules/exam` 16 s; the other folders 11 s or less.
  Stock and assets are 260 of 613 s (42%) in 119 of 636 files (19%).

### Slowest files (median of 8 runs, ms)

| File | Tests | ms |
|---|---|---|
| `src/modules/stock/__tests__/documentsErrors.test.tsx` | 6 | 14 826 |
| `src/modules/codes/__tests__/CodesPage.labels.test.tsx` | 13 | 12 997 |
| `src/modules/assets/__tests__/AssetCardsPaging.test.tsx` | 8 | 12 204 |
| `src/pages/definitions/__tests__/DefinitionEditorPage.registerTenant.test.tsx` | 15 | 10 680 |
| `src/modules/stock/__tests__/DocumentForm.twoSides.test.tsx` | 16 | 10 553 |
| `src/modules/codes/__tests__/CodesPaging.test.tsx` | 5 | 10 365 |
| `src/components/layout/__tests__/navRoleWalk.test.tsx` | 6 | 9 178 |
| `src/modules/stock/__tests__/DocumentForm.oneSide.test.tsx` | 12 | 8 199 |
| `src/modules/stock/__tests__/documentsIdempotency.test.tsx` | 11 | 6 915 |
| `src/modules/assets/__tests__/DocumentForm.test.tsx` | 15 | 6 838 |
| `src/modules/assets/__tests__/CardActions.test.tsx` | 25 | 6 735 |
| `src/components/diagram/__tests__/DiagramEditPane.test.tsx` | 19 | 6 417 |

The full top 40 is in `agg.out`. All 8 runs agree on the order (the file column `8` of each line).

## 3. Patterns behind the slow files (read in the source)

1. **Loops that re-render the whole screen per case.** `web/src/modules/stock/__tests__/documentsErrors.test.tsx`: `for locale of [en, ru, kk]` ×
   `for reason of ALL` does `cleanup()` + a full `issueRefused` render () per reason, in 3 tests of 60 s timeout each,
   with `findBy*` timeouts of 15 s (). The assertion is "the message of reason R in language L is shown in the
   confirm dialog". The message lookup (`stockMessages[locale][key]`) is data; the render is the same dialog each time.
   Candidate: render once and `rerender` with a new error, or test the mapping function and render one reason per
   language. Estimate: 14.8 s to about 2..4 s. Risk: low-medium, the render path of one reason per language stays.
2. **Paging tests that click "load more" N times through a real page.** `web/src/modules/codes/__tests__/CodesPage.labels.test.tsx` clicks `codes-load-more`
   10 times and awaits a row per page for the "stops at 1000" case; `CodesPaging.test.tsx` and `AssetCardsPaging.test.tsx`
   are the same class. Candidate: test the cap in the hook/model with `renderHook` (the setup file's own comment, and the
   `T-1793` rule in the project instructions, already say a 10 500-row render in jsdom failed), keep one page-level case.
   Estimate: about 30 s together. Risk: medium; the page wiring of the cap must stay covered once.
3. **Per-file twin families.** Stock has `DocumentForm.{defaults,negativeBalance,oneSide,twoSides,pickers,responsible,voiceFill,voiceHint,voiceLines}`
   (9 files) and `CountsPage.{differences,forms,layout,order,paperwork,posting,print,scan,sheet}` (9 files), assets has
   `DocumentForm`, `DocumentForm.pickers`, `DocumentForm.responsible`. Each file pays its own environment + import
   (section 2) and its own `vi.mock` block (the three seen start with the same 3 mocks, e.g. `web/src/modules/stock/__tests__/documentsErrors.test.tsx`,
   `web/src/modules/codes/__tests__/CodesPage.labels.test.tsx`). Candidate: group the small ones of one family into one file with a shared
   `describe` setup (the kits `stockTestKit`, `countsTestKit`, `codesTestKit` already exist); keep the big ones apart
   so the pool still balances. Estimate: each removed file saves the file's environment + import share; with
   55% overhead over 629 files and a median of 0.97 s per file that is up to about 0.5 s per merged file,
   so merging 100 small files gives about 50 s of CPU (about 8%). UNVERIFIED: not measured per file.
4. **Stock and assets duplicates in kind, not in code.** `src/modules/stock/documents` and `src/modules/assets` both
   have document form, document page, opening form and paging tests with the same shape (`DocumentForm*`, `DocumentsPage`,
   `OpeningForm`/`DocumentOpening`). These test two different modules, so the risk of merging is high; the candidate is
   a shared parametrised test of the common form component, only if the component is shared in `src/` (UNVERIFIED:
   I did not diff the two components).
5. **Layout/role walks.** `navRoleWalk.test.tsx` (6 tests, 9.2 s) walks roles over the nav; the Elixir side pins the
   same roles. Candidate: leave as is until the owner decides which side owns the role table.
6. **Sleeps and long waits.** Not audited: a grep for `waitForTimeout`/`setTimeout` was not run in this task.
   UNVERIFIED.

## 4. Settings

- Workers: `lf.sh` sets `VITEST_MIN_THREADS=1 VITEST_MIN_FORKS=1 VITEST_MAX_THREADS=3 VITEST_MAX_FORKS=3`, `nice -n 10`,
  `timeout 1800`, one web check at a time machine-wide (comment at `lf.sh`). `web/vite.config.ts` maps
  `VITEST_MAX_FORKS`/`VITEST_MAX_WORKERS` to `maxWorkers` (vitest 5 dropped `poolOptions` and the `MIN` variables, so the
  MIN settings are dead). The CI job's own worker count was not read (UNVERIFIED).
- `web/vitest.config.ts` has one setup file (`tests/support/vitest.setup.ts`, an `afterEach` that resets the request gate).
- No `environmentMatchGlobs`: the environment is chosen by a header comment per file (470 jsdom, 16 node, section 1). The
  `tests/unit` (39 files) and `src/utils`, `src/lib`, `src/api` (68 files together) are mostly node-class tests; sections
  of the median table show them under 1 s in total. Candidate: check which of the 470 jsdom files touch no DOM
  (jsdom costs the 29% share). UNVERIFIED: a per-file DOM check was not done.
- The `guards` run (`web/package.json`) is a second vitest start with 7 spec files and `--reporter=verbose`; its time is
  not in the figures above (UNVERIFIED).
- `npm run check` is typecheck, lint, test, guards in sequence (`web/package.json`); the logs show the whole web check at
  1341 s (T-4051) and 4346 s (T-4046) — the second includes waiting for the machine-wide lock, so only the vitest
  `Duration` line is used here.

## 5. Mobile (flutter)

- Job: `Mobile gate (flutter analyze + test + build)` (`.github/workflows/ci.yml`) runs `flutter analyze`, `flutter test`,
  a Chrome-only crypto test, a debug APK build and a release web build, each only when `needs.changes.outputs.mobile != 'false'`
  (`.github/workflows/ci.yml`). Whether the analysis or the test dominates the job: UNVERIFIED. The two newest successful CI runs
  I opened (`gh api .../runs/47465246739/jobs`) had the job skipped, and the team's check logs contain no flutter run, so
  there are no durations for the 131 test files.
- By count, `features/stock` is 36 of 131 files; 14 of them are `voice_*`/`*voice*` and `*_shots_test` files
  (`apps/mobile/test/features/stock/`). The same grouping candidate as section 3, pattern 3 applies. Without durations
  no estimate is given.
- `apps/mobile/test/guards` (12 files) and `docs` (2) are source scans; they are cheap to run, but cheap is not measured.

## 6. Coverage and mutation tools

- Coverage: `web/package.json` has `test:coverage` and `@vitest/coverage-v8` (). **It was not run** (no suite run
  allowed here), so no test is marked redundant by coverage. A run is the first step of the follow-up: per-file coverage
  against the twin families of section 3, to see which files cover lines no sibling covers.
- Mutation testing: none in the repo (`git ls-tree` finds no stryker or lcov file; no stryker in `package.json`).
- Flutter: `flutter test --coverage` exists in the SDK; not used in CI (`.github/workflows/ci.yml` runs plain `flutter test`).

## 7. Candidates, estimate and risk (for the owner to read, nothing is done)

| # | Candidate | Estimated saving of the vitest step | Risk |
|---|---|---|---|
| 1 | `documentsErrors` loop: one render per language, not per reason | about 10 s CPU | low |
| 2 | Move the 1000-row cap and paging tests to hook level (3 files) | about 30 s CPU | medium |
| 3 | Group the small files of the stock/assets/codes families | up to about 50 s CPU (about 8%) | low-medium |
| 4 | Switch the jsdom files that need no DOM to `node` | UNVERIFIED (part of the 29% environment share) | low |
| 5 | Run `test:coverage` once to find redundancy | none, it is the measurement | none |

Measurement rule for any change that follows: the vitest `Duration` line and the `tests/environment/import` percentages
of the check log, the median of at least 5 runs before and after, with `agg.py` over the same file set.

## What this page does NOT show

- Not a single test was run; every number comes from earlier logs of the team's own check step, not from CI of the product.
- The per-file environment and import time (the 55% overhead) is not broken down per file.
- Wall time under CI's worker count; the guards run; the time of the type-check and the lint.
- Any flutter duration; whether a mobile test is redundant.
- Whether any test is redundant by coverage or by mutation: none was run, no mutation tool exists.
- Duplicates between stock and assets components (not diffed), sleeps and long waits (not searched).
