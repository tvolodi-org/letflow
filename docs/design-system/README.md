# Letflow platform design system in `web/`

The values (colours, type, space, component CSS, logos) are made in the separate design repo
`letflow-design` (decisions D-080, D-081). `web/` only receives generated files. Nobody edits them by
hand; to change a value, change the design repo first and refresh.

## Where the files came from

| File in this repo | Source (design repo) |
|---|---|
| `web/src/styles/tokens.css` | `platform/tokens.css`, generated from `tokens.json` by `core/tools/build_tokens.py` |
| `web/src/styles/components.css` | `platform/style-guide/components.css` |
| `web/src/fonts/*` (woff2 files and OFL texts; the `@font-face` urls in `components.css` are `../fonts/...`) | `core/fonts/` |
| `web/public/brand/*` (logos, app icons, og image) | `core/brand/` |

## Refresh

```
cd <path to>/letflow-design
python3 -I core/tools/build_tokens.py platform --check     # must say "up to date"
core/tools/release.sh platform "$(mktemp -d)"              # note the directory it prints
cp <dir>/css/tokens.css <dir>/css/components.css <repo>/web/src/styles/
cp <dir>/fonts/* <repo>/web/src/fonts/
cp <dir>/img/* <repo>/web/public/brand/
```

## Hand-written files next to them

- `web/src/styles/legacy-bridge.css`: the old token names (`--surface-page`, `--color-brand-600`, ...) as aliases of
  the new tokens, for one release (design repo `platform/NOTES.md` section 4). New code uses the new names. Remove the
  file once `web/src/styles/__tests__/legacyBridge.test.ts` has no old name left to list.
- `web/src/styles/base.css`: page ground and body type (sans family).
- Import order in `web/src/main.tsx`: tokens, components, bridge, base.

## Theme and fonts

- `data-theme="light|dark"` on `<html>`; without it the system setting applies. A script in `web/index.html` reads
  `localStorage["lf-theme"]` before first paint; `ThemeToggle` (`web/src/components/ui/ThemeToggle.tsx`) writes both.
- Geologica, Onest and IBM Plex Mono are self-hosted (D-089): `@font-face` in `components.css` points at `web/src/fonts/*.woff2`, which vite emits as hashed, immutable assets in `dist/assets/`. No Google font host is named anywhere in `web/`. The bundled style guide under `/design-system/` carries its own `fonts/` copy (`scripts/sync-design-system.sh`). The static host of `dist/` is outside this repo: it must serve `.woff2` as `font/woff2` with a long cache (hashed names).
- Tenant branding writes `--tenant-current` (and the derived `-strong`, `-tint`, `--tenant-on-current` and the `-dark` set) from
  `primary`; a colour that gives under 4.5:1 for on-current text on paper-raised is refused and the Letflow teal stays.
  `secondary` stays in the allowlist but is unused.


## Data-display components (T-1166)

In `web/src/components/ui/`, styled only by `components.css` classes: `DataTable` (sort, selected, error/retired rows,
density, skeleton rows, empty, load error with retry), `PaginationControls`, `FilterBar` (layout only; chips with
remove; clear only when a filter is active), `StatusPill` (tone + glyph + word), `Tabs`, `TreeView`, `EmptyState`,
`Skeleton`, `Tally`, `Steps`. `StatusBadge` is now a thin wrapper over `StatusPill` until its callers move to a
per-module tone/glyph map. Fixed labels (Previous, Try again, Expand...) have English defaults and a `labels` prop;
the page passes the translated text.

## Behaviour rules

The behaviour rules kept from the retired `docs/frontend/design-system.md` (ConfirmDialog, status, pagination,
FilterBar, DynamicForm mapping, toast timing, process canvas, breakpoints) are in [principles.md](principles.md).

## Gate A style check

The check of the six phase A screens before the owner's Gate A look, with its open items:
[gate-a-style-check.md](gate-a-style-check.md).

## Accessibility beyond forms

Contrast, dialog focus, reduced motion, headings and landmarks: [accessibility.md](accessibility.md).

## List and record screens

One shell for every list + record screen: `ListDetail` (divider, collapse, remembered size, Back under 900 px, Escape).
The old `MasterDetail`, `masterDetailBack` and the hand-written `lf-md` rules are gone (slice 6, T-1892), and the guard's
ratchet list is empty. The decision and the slice plan: [master-detail-verdict.md](master-detail-verdict.md).

## Layout rules

- [`page-header-actions.md`](page-header-actions.md): where the title, the primary actions and the filters sit on list and
  document screens, and the one "New" menu for many creation kinds (T-1953). The inventory is
  [`list-screen-layout-audit.md`](list-screen-layout-audit.md).
- The width of the content column is the page type: `data` fills the window (lists, tables, boards, registers,
  master-detail), `form` is the narrow column of one record (create, edit, settings) and `reading` is the measure
  column (long text, help). The default is `data`, so a screen that says nothing fills the window; a screen opts out
  of it by declaring its type — the `pageType` prop of the page header
  (`web/src/components/ui/PageHeader.tsx::PageHeader`) or the declaration component itself
  (`web/src/components/layout/pageType.tsx::PageTypeDeclaration`). The width follows the screen, not the route: a
  hand-kept list of paths that decides the width of a screen is not allowed (T-5100..T-5103, design rule 16).

## Consistency scan

The owner's scan of 15 Dec 2026, verified read-only: the 'nv' items of the consistency scan — the stock
count print, the exam certificate, the procurement and MES approval tables, and the search, filter, sort and
empty state of the twelve named lists:
[consistency-scan-2026-12-15.md](consistency-scan-2026-12-15.md).

## Owner review checklist

Every finding the owner made in his reviews, each with the lesson added (a rule, a checklist line or a guard test),
how a reviewer checks it at 1440 and 390 px, and the guard tests still missing. Every design gate and GUI review checks
the whole list: [owner-review-checklist.md](owner-review-checklist.md) (D-145).
