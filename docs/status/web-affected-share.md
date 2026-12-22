# Share of the web tests that a diff selects (T-5042, step 1)

Read on 2026-12-22 at `origin/main` = `239d3d40a`. Question: if a push runs only the web tests that
`vitest related` selects for its changed files, how much of the suite is that?

## Result

| Measure over the last 30 merges that touched `web/` | p50 | p90 | mean |
|---|---|---|---|
| `vitest related` alone, share of tests (%) | 15.3 | 28.8 | 18.7 |
| With the whole-suite fallbacks of the team's push check (%) | 18.9 | 100.0 | 31.0 |

- The p90 of the selection itself is **28.8 %, under the 40 % threshold** of the task.
- 5 of the 30 merges fall back to the whole suite in the team's push check: 4 change a path outside
  `web/` that the frontend gate reads, 1 changes the shared test support. That is why the second
  row has a p90 of 100 %.
- The `ci_select` selection of the merge queue picks backend tests only; it has no web selection.

## State of step 2

- **Per push: already in place.** The team's checks step runs type-check, lint, `vitest related` on
  the changed web files and the guards (team task T-4678, with fixture-diff tests of the selection
  and of each fallback). A rework round and the full check before publish still run the whole suite.
- **Full suite on the trunk in shards of 3 minutes or less: not built.** It belongs to the team's
  repository, not to this one.
- **The product's own CI is unchanged.** The required check "Frontend gate (npm run check)" still
  runs the whole suite.

## Minutes

| | minutes | source |
|---|---|---|
| Before: the whole web run alone | 11.1 (665 s); 24.2 wall with the lock wait | team test audit of 2026-12-22 |
| After: related unit-test step, all runs (31), p50 / p90 | 3.4 / 7.9 | team checks logs, last 6 days |
| After: related unit-test step, 1 to 5 changed files (9), p50 / p90 | 0.9 / 6.0 | same |

"Before" and "after" are not the same method. "After" is the duration of the `vitest related` step
only: it leaves out type-check, lint, guards and the wait for the web lock. The machine load of
the runs differs too.

## What the selection does not see

`vitest related` follows imports. A test that reads its input from disk is not selected when that
input changes. 92 test files under `web/src` and `web/tests/unit` use `readFileSync`, `readdirSync`
or `import.meta.glob` (a text search, so an upper bound). The push check has no exact set for the
web yet: the guards always run, and the whole suite runs before publish. Before the whole suite
leaves the publish path, the exact set of the test tier policy (money, ledger, access, D-170) needs
to name these tests. The policy page `docs/test-tiers.md` was not on the trunk at this revision;
the portfolio test policy (D-289) sets the three tiers.

## Method

- Merges: the last 30 first-parent commits of `origin/main` that change a file under `web/`.
- Selection: each merge in its own extracted tree; vitest's `getRelevantTestSpecifications` with the
  changed, not deleted, `web/` files as `related`, without `tests/e2e` and `tests/guards`. No test ran.
- Tests per file: `vitest list` at `239d3d40a` (5470 tests in 733 files). A selected
  file that no longer exists counts as an average file. The figure of 7176 tests in the task was not
  reproduced by this listing.
- The dependency versions (`node_modules`) are those of `239d3d40a` for every merge.

## Per merge (newest first)

| Merge | Changed web files | Selected test files | Selected tests | Share % | Whole-suite fallback |
|---|---|---|---|---|---|
| `152f267b0` | 1 | 43 | 285 | 5.2 | gate path outside web/ |
| `7e230a902` | 8 | 106 | 833 | 15.2 | - |
| `69227f749` | 8 | 106 | 833 | 15.2 | - |
| `207bf6ccc` | 1 | 43 | 285 | 5.2 | gate path outside web/ |
| `8b80fb5c5` | 1 | 1 | 1 | 0.0 | - |
| `2bfd6a4f4` | 1 | 1 | 16 | 0.3 | - |
| `3a4506de6` | 4 | 11 | 132 | 2.4 | - |
| `1252b002e` | 2 | 730 | 5451 | 99.7 | shared test support |
| `72bb2a4cb` | 8 | 105 | 828 | 15.1 | - |
| `165bf50c5` | 6 | 11 | 143 | 2.6 | - |
| `b088164ed` | 1 | 164 | 1407 | 25.7 | - |
| `82aba24c8` | 13 | 155 | 1318 | 24.1 | - |
| `441a1e448` | 7 | 119 | 1081 | 19.8 | - |
| `99cae1c8e` | 3 | 8 | 104 | 1.9 | - |
| `dec25171c` | 1 | 1 | 59 | 1.1 | - |
| `2d2b17418` | 3 | 47 | 292 | 5.3 | - |
| `ab73ea4ef` | 3 | 115 | 1040 | 19.0 | - |
| `404368abd` | 9 | 115 | 1040 | 19.0 | - |
| `6b3cc151d` | 7 | 113 | 1032 | 18.9 | - |
| `dc69a9489` | 6 | 113 | 1032 | 18.9 | - |
| `69141d496` | 2 | 95 | 717 | 13.1 | gate path outside web/ |
| `8afb3b655` | 20 | 397 | 3369 | 61.6 | - |
| `5957abf07` | 11 | 115 | 1065 | 19.5 | - |
| `506d94ced` | 10 | 111 | 1003 | 18.3 | - |
| `00e26fb2c` | 17 | 105 | 841 | 15.4 | - |
| `475167a07` | 9 | 110 | 994 | 18.2 | - |
| `e341bebc4` | 11 | 141 | 1242 | 22.7 | - |
| `2d65803f9` | 1 | 43 | 285 | 5.2 | gate path outside web/ |
| `e6950ba9f` | 7 | 104 | 786 | 14.4 | - |
| `669f89726` | 23 | 353 | 3092 | 56.5 | - |
