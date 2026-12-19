# The side menu as data: a menu register (design)

Written 16 Dec 2026 by the business analyst (task T-4628), for the owner's question: "How is the side menu organized? As I
understand it should be a register (db table) where we put a record with parameters and the screen function shows the required
items as the required structure. It should be routine."

**Amended 16 Dec 2026 (task T-4629)** with the owner's three additions: a menu hierarchy, a quick search over the menu, and the
collapse of the menu with its control in the upper part. They are section 4. The slice table is section 5. The owner then made one
point explicit: the collapse control and the search box are pinned at the top, and only the tree scrolls (section 4.4).

**Design only. No code is changed and no build task is queued.** Every statement about today was read in the code on the trunk,
commit `d5361519b`, and for the three additions on commit `4e2fa6a99`. Each one names its file and line.

## The short answer

- You are right about the target. Today there is no menu register. The menu is a list written in code.
- The list is not flat and not untranslated. It has three groups, and its labels exist in English, Russian and Kazakh
  (one label is missing, see 1.6).
- The standard way is: the menu items are records, each module brings its own records, one screen function draws them, and a
  company keeps only its own changes in a table.
- The work is five slices, each merged on its own (section 5). The first is small: one server endpoint and one module moved
  over. Nothing changes for the user on that day. Then come the hierarchy, the search, the collapse control and the other modules.
- Collapse to icons is already built and already remembered per user. Its button is at the bottom of the menu, inside the part that
  scrolls, which is why you have to scroll down to find it (section 4.3). Moving it to a pinned place at the top is a few-line fix:
  2 files, about 20 lines (section 4.4). Nothing is built or queued here.

## 1. How the menu works today

### 1.1 Where the items are written

There are three sources. The web shell joins them in the browser.

| Source | What it gives | Where |
|---|---|---|
| The platform's own items | 35 items, each with address, group, English label and permission | `web/src/components/layout/AppShell.tsx` |
| The modules' items | 38 items in 10 modules, each with address, English label and permission | until T-4711 `navItems` in `web/src/modules/<module>/index.ts`; now the `:menu` of each module's manifest (T-4711 deleted the web lists); the list of modules is `web/src/modules/registry.ts` |
| Processes a person can start | one item per active process definition that declares a menu entry and that this person may start | the server answers `GET /api/v1/definitions/startable` (`lib/letflow/routers/definitions.ex::GET /api/v1/definitions/startable`, `lib/letflow/definitions/startable.ex`); the shell turns the answer into items at `web/src/components/layout/startableNav.ts` |

So two parts of the menu are data from the server: the start items of processes and, since T-4711, the modules' items (the `:menu` of each manifest, answered by `GET /api/v1/me/menu`, drawn by `web/src/hooks/useMenu.ts`). Only the platform's own 35 items are still code (`web/src/components/layout/AppShell.tsx`).
There is no menu table in the database.

### 1.2 Groups and order

- There are **three groups**, fixed in code: Work, Company administration, Platform
  (`web/src/components/layout/AppShell.tsx`). A group with no visible item is not drawn
  (`web/src/components/layout/navVisibility.ts`).
- A platform item names its group itself (`web/src/components/layout/AppShell.tsx`).
- **A module item cannot choose a group.** Every module item is put into Work
  (`web/src/components/layout/navVisibility.ts`). Since T-4711 a module item chooses its sub-group with `parent` in its manifest `:menu` record (for example the "Asset settings" entry of the assets manifest, `lib/letflow/modules/assets/assets.ex`).
- A process item names a group key; a key the shell does not know goes to Work (`web/src/components/layout/startableNav.ts`).
- There is a second level: the manifest `:menu` records carry groups and `parent`; `Letflow.Modules.Menu.for_caller/3` returns `groups`, `web/src/hooks/useMenu.ts` passes `parent` through and `web/src/components/layout/NavTree.tsx` draws them as branches (`lf-sidenav__branch`). The platform's own 35 items have no sub-group.
- **The developer sets the order.** Platform items: the order of the lines in `web/src/components/layout/AppShell.tsx`. Then the process items, in
  the order of the definition name (`lib/letflow/definitions/startable.ex`, `web/src/components/layout/AppShell.tsx`). Then the module items: modules in the order of
  `web/src/modules/registry.ts`, and inside a module in the order of the `order` of its manifest `:menu` record (`lib/letflow/modules/menu.ex::for_caller`).
- A company cannot change the order and cannot hide an item. A user cannot either; a user can only collapse the menu to icons
  or change its width (`web/src/components/layout/AppShell.tsx`).

### 1.3 Who sees what: the permission filter

- The server tells the browser the permissions of the signed-in person (`GET /api/v1/me/access`,
  `lib/letflow/routers/me.ex::GET /api/v1/me/memberships`).
- **The filter runs in the browser.** An item is shown when the person holds its permission
  (`web/src/components/layout/navVisibility.ts`, called from `web/src/components/layout/AppShell.tsx`).
- Two extra rules are in the same place: a platform-only item needs the platform company (`web/src/components/layout/navVisibility.ts`), and
  "Import data" needs at least one type the person may import (`web/src/components/layout/navVisibility.ts`, `web/src/components/layout/AppShell.tsx`).
- One item has a special rule: "Register Tenant" is hidden when the server offers the same thing as a process item
  (`web/src/components/layout/AppShell.tsx`).
- While the permissions are loading, or if they cannot be read, no item with a permission is shown (`web/src/components/layout/navVisibility.ts`).
- The filter is presentation only. The pages and the server check the permission again (`web/src/router.tsx::admin/approval-rules -> ApprovalRulesPage` for one page,
  `lib/letflow/routers/approval_rules.ex::GET /api/v1/approval-rules` for its server route).

### 1.4 A module the company has not installed

- **No. A company administrator does not see the items of a module that the company has not installed.**
- The browser asks the server which modules are installed (`GET /api/v1/me/modules`, `web/src/hooks/useInstalledModules.ts`).
- The server reads the company's own table `tenant_modules` and returns only the rows with status `active`
  (`lib/letflow/routers/me.ex::GET /api/v1/me/problem-reports`, `lib/letflow/modules/installs.ex`).
- The shell takes the items of those modules only (`web/src/modules/registry.ts`, `web/src/components/layout/AppShell.tsx`).
- Typing the address of such a page gives "not found" (`web/src/components/routing/ModuleGuard.tsx`).
- An exception to notice: a platform item that belongs to a module's subject is not tied to the module. "Time codes" is an HR
  subject, but it is a platform item with no module condition (`web/src/components/layout/AppShell.tsx`), so an administrator with the permission sees
  it without the HR module.

### 1.5 Install and uninstall

- **Install:** the new row in `tenant_modules` makes the module's items appear. The install page tells the browser to read the
  list of modules again (`web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx`). No menu record is written.
- **Uninstall:** the row is kept and its status becomes `uninstalled` (`lib/letflow/modules/installs.ex`). The items disappear for the same
  reason as in 1.4. Reactivating brings them back (`lib/letflow/modules/installs.ex`). Uninstall is switched off by default
  (`lib/letflow/modules/installs.ex`).
- **A new menu item for an existing module needs a code change and a new release of the web application.** This is the main
  difference from what you expect.

### 1.6 Labels and languages

- A module writes its label as an English word (`web/src/modules/types.ts`).
- **The menu is translated anyway.** One file holds the words of every item in en, ru and kk, looked up by the item's address
  (`web/src/components/layout/navMessages.ts`, used at `web/src/components/layout/AppShell.tsx`). The group names are in the same file
  (`web/src/components/layout/navMessages.ts`).
- An address with no line in that file is shown with the English word (`web/src/components/layout/navMessages.ts`).
- **One item has no line today:** "Exam builder" (`web/src/modules/exam/index.ts`). A Russian or Kazakh user sees it in English.
- So a module's words are kept outside the module, in a platform file that must be edited for every new item.
- Process items bring their own three labels from the definition (`lib/letflow/definitions/entry.ex`, `web/src/components/layout/startableNav.ts`).

### 1.7 Icons

- Icons are a third list, again by address (`web/src/components/layout/navIcons.tsx`).
- An address with no icon shows the first letter of its label (`web/src/components/layout/navIcons.tsx`).
- All process items share one icon (`web/src/components/layout/navIcons.tsx`).
- Today 9 of the 35 platform items and 37 of the 38 module items (only `/admin/codes` has one) have no icon and show a letter. Three lines of the icon list
  name addresses that are no longer in the menu (`/stock`, `/stock/journal`, `/assets`; `web/src/components/layout/navIcons.tsx`).

### 1.8 Was the PM's reading right?

| The PM's reading | What the code says |
|---|---|
| The menu is code, a static list per module, registered in `registry.ts` | Right, for the module items. The platform's 35 items are in `AppShell.tsx`, and process items come from the server. |
| `AppShell.tsx` builds the menu from it | Right. |
| No table | Right. |
| No grouping or order parameters | Half right. There are three groups and a platform item names its group. A module item has no group parameter. No item has an order parameter. |
| Labels not translated (en/ru/kk) | Not right. They are translated in `navMessages.ts`. One label is missing. |

## 2. The standard way

### 2.1 The practice

Large business applications keep the menu as records and draw it with one generic function:

- each record says what the item is: its parent, its order, its label, where it leads, who may see it;
- a module brings its own records and the install puts them in place;
- an administrator of the company may hide or reorder items, and an upgrade of the product does not undo that;
- hiding an item is never a security measure. Access stays with roles and permissions.

Sources for this practice. They are named from professional knowledge and were **not opened for this page, so both are
UNVERIFIED**:
1. Odoo, developer documentation: the menu model `ir.ui.menu` (records with parent, sequence, action and groups, loaded from each
   module's data files at install). UNVERIFIED.
2. Salesforce, administrator help: Lightning apps and their navigation items (the administrator chooses and orders the items of
   an app, visibility of the underlying object stays with permissions). UNVERIFIED.

### 2.2 The record

| Field | Meaning | Example |
|---|---|---|
| `key` | stable name of the item, never reused | `stock.balances` |
| `parent` | the group or sub-group it sits in | `work.stock` |
| `order` | place among its neighbours, in steps of 10 | `20` |
| `label` | the words in en, ru and kk, owned by whoever owns the item | Balances / Остатки / Қалдықтар |
| `route` | the screen it opens | `/admin/stock/balances` |
| `permission` | the permission a person needs to see it | `StockRead` |
| `module` | the module that brings it; empty for a platform item | `stock` |
| `icon` | a name from the icon set the web application already uses | `Boxes` |
| `visible` | shown or hidden; the company administrator may set it to hidden | shown |

A group or a sub-group is a record too, with the same `key`, `parent`, `order`, `label`, `module` and `icon`. It has no `route` and
no `permission`: it is shown when something inside it is shown.

The shell reads the records of the signed-in person, builds the tree and draws it. It has no knowledge of any module.

### 2.3 Where the records live

Two layers. This matters more than the word "table".

1. **The default records** are declared by each module in its manifest, next to its permissions, and by the platform for its own
   items. They arrive with the release, like the permissions do. An installed module contributes its records; an uninstalled one
   does not.
2. **The company's changes** are rows in a table in the company's own schema: "this company hid `stock.quick_count`", "this
   company moved `hr.orders` to place 5". No row means the default. A new company starts with an empty table and a full menu.

Copying all default records into every company's table at install would also work, but then every new or renamed item needs a
data migration in every company. See owner decision 1.

### 2.4 What the platform already has for this

Two existing registers were compared, item by item. A: the **module registry**, that is the manifests plus the company table
`tenant_modules`. B: the **approval rules** register of the company administrator (the four-eyes switch).

- What a module brings is declared in its manifest (`lib/letflow/modules/module.ex`, permissions and route rules today).
  **Reused:** menu records become one more optional part of the manifest.
- Whether a module is on for a company is one row in `tenant_modules` (`lib/letflow/modules/tenant_module.ex`,
  `lib/letflow/modules/installs.ex`). **Reused:** the same row decides whether the module's items are in the menu. No second switch.
- Install and uninstall write that row and nothing else is needed (`lib/letflow/modules/installs.ex`). **Reused:** no menu rows are
  written or deleted at install or uninstall.
- The approval rules keep **only the company's changes**: no row means the default, the table starts empty
  (`priv/repo/migrations/20261115200001_create_approval_rule_settings.exs`). **Reused:** the table of hidden and
  moved items has the same shape.
- The approval rules have one admin page as list and detail panel, with its own permission
  (`web/src/pages/admin/approval-rules/ApprovalRulesPage.tsx`, `web/src/router.tsx::admin/approval-rules -> ApprovalRulesPage`). **Reused:** the later "Menu" page of
  the company administrator follows it.
- The approval rules write an audit line for every change (`lib/letflow/approval_rules.ex::Letflow.ApprovalRules.put`). **Reused:** hiding or moving an
  item writes one too.
- The approval rules demand a typed reason for a change, because they weaken a control (`lib/letflow/routers/approval_rules.ex`).
  **Deviates because** hiding a menu item weakens no control: access does not change. No reason is asked.
- The module registry is read by the browser as a list of module ids only, and the browser knows the items itself
  (`lib/letflow/routers/me.ex::GET /api/v1/me/problem-reports`, `web/src/modules/registry.ts`). **Deviates because** that is the gap itself: with a register the
  server must answer the items, not only the module ids.
- Also already here: process menu entries with labels in three languages and a group, answered by the server per person
  (`lib/letflow/definitions/entry.ex`, `lib/letflow/definitions/startable.ex`). **Reused:** the same label shape and the same rule that an
  item the person may not use is absent from the answer.

#### For the three additions of the owner

The same kind of problem was compared in other places of the product: the tree screens of the **org** module and of the
**locations** module (hierarchy), the list screens with tools on `ListDetail` in **stock** and **assets** (narrowing a list by
typing and filters), and the remembered pane layout of those same screens (collapse).

- The application shell `AppShell` draws the menu, the drawer and the collapse button (`web/src/components/layout/AppShell.tsx`).
  **Reused:** the three additions are built into this shell. No second shell and no second menu.
- A tree component exists, `TreeView`, used by the org and locations screens (`web/src/components/ui/TreeView.tsx`,
  `web/src/modules/org/UnitsPage.tsx`, `web/src/modules/locations/LocationTreePage.tsx`). **Deviates because** it is a selection
  tree: its rows are `div`s with `role="treeitem"` and an `onSelect` callback (`web/src/components/ui/TreeView.tsx`). A menu item must stay a real
  link, so that "open in a new tab" and the current-page mark keep working. The menu uses nested lists of links with an
  open/close button on each group. From `TreeView` it takes the chevron icon and the indent by level.
- Narrowing by typing exists on list screens, in the tools slot of `ListDetail` (`web/src/components/ui/listDetail/ListDetail.tsx`)
  and in `FilterBar` (`web/src/components/ui/FilterBar.tsx`). **Reused:** the same input style and the same behaviour (narrows as
  you type, a clear way back to the full list). **Deviates because** those components hold no matching logic for a tree, and
  `FilterBar` holds no values at all (`web/src/components/ui/FilterBar.tsx`). Keeping the parents of a match is a new pure function of about 70 lines.
- There is no search over the menu today. `web/src/components/layout/AppShell.tsx` draws the groups and links and nothing else. **New.**
- A drawer for narrow screens exists: a menu button in the top bar (`web/src/components/ui/TopBar.tsx`), the drawer itself under
  900 px (`web/src/styles/components.css`), closing on Escape, on the dark background and on navigation
  (`web/src/components/layout/AppShell.tsx`). **Reused:** unchanged. The search field and the tree sit inside it.
- Collapse to a 64 px icon rail exists: the button (`web/src/components/layout/AppShell.tsx`), the divider that also collapses (`web/src/components/layout/AppShell.tsx`),
  the width token (`web/src/styles/tokens.css`), the rail styles (`web/src/styles/components.css`) and its words in en, ru
  and kk (`web/src/components/ui/layout/layoutMessages.ts`). **Reused:** all of it. Only the place of the button changes.
- The per-user preference store exists. Table `user_preferences`, one row per user and key, in the company's own schema
  (`priv/repo/migrations/20261105600001_create_user_preferences.exs`), context `Letflow.UserPreferences`, routes
  `GET` and `PUT /api/v1/me/preferences` (`lib/letflow/routers/me.ex::GET /api/v1/me/modules`). The collapse state is already in it: key `ui.layout`,
  field `shell.sidenav.collapsed` (`web/src/api/preferences.ts`, `web/src/components/ui/layout/splitEngine.ts`), with a
  copy in the browser for when the server does not answer (`web/src/hooks/useLayoutPrefs.tsx`). The stock and assets screens
  remember their collapsed panes in the same document. **Reused:** no new key, no new table, no new route.

### 2.5 Core and company customization

- **Core (as in the practice above):** the record with its fields, the manifest contribution, the per-person answer of the
  server, one generic renderer.
- **Company customization:** hide an item, change the order. Both are safe at upgrade, because they are kept by the item's stable
  `key` beside the defaults and never edit them. Renaming items and inventing new groups per company are not proposed now.

### 2.6 Baseline check

- baseline: 1 (access only through roles and permissions) followed. The record names a permission. Hiding grants and removes nothing.
- baseline: 2 (list with a detail panel) followed, for the later admin page "Menu".
- baseline: 4 (sensible defaults for a new company) followed. An empty table gives the full default menu.
- baseline: 6 (audit of changes) followed. Hide and reorder are audited.
- baseline: 7 (one way to do a thing) followed. Manifests, `tenant_modules` and the override pattern of approval rules are reused.
- baseline: 8 (settings are settings) followed. Hide and reorder sit on one company administration page, with no workflow.
- baseline: 10 (three languages) followed. A record is not valid without en, ru and kk.

For the three additions:

- baseline: 1 followed. The tree and the search work only over the items the person's permissions already allow.
- baseline: 5 followed in its sense for a menu: the person can search it. Sort is the fixed `order` of the records.
- baseline: 7 followed. The existing shell, drawer, rail and preference store are used (see 2.4). The one new piece is the matching function.
- baseline: 10 followed. Group names in three languages, search in the language of the person, behaviour at 390 px in section 4.

The keyboard and open/close behaviour in section 4 follows two sources. Both are named from professional knowledge and were
**not opened for this page, so both are UNVERIFIED**:
1. W3C WAI, ARIA Authoring Practices Guide, pattern "Disclosure", example "Disclosure Navigation Menu" (site navigation is links
   inside sections that a button opens and closes). UNVERIFIED.
2. W3C, Web Content Accessibility Guidelines 2.2, success criterion 2.1.1 "Keyboard" (every function works from the keyboard). UNVERIFIED.

On the rule "a human = a process, no human = a function": drawing the menu is a system function. Hiding an item is one settings
form with no routing and no waiting. Neither is a business process. No register or ledger posting is involved.

## 3. The gap

1. Menu items are written in the web application's code. A new item needs a web release.
2. One item is described in up to three places: its address and permission (module or shell), its words (`navMessages.ts`), its
   icon (`navIcons.tsx`). They drift: one label and most icons are missing today.
3. A module cannot say which group its items belong to. At the cut (`d5361519b`) all 36 module items went into one flat group, Work; since slice 5 the manifests' `:menu` carries groups (Warehouse, HR, Organization, ...).
4. No item has an order number. The order is the order of lines in code.
5. The module manifest on the server knows nothing about the menu, and no endpoint answers "the menu of this person".
6. A company administrator cannot hide or reorder anything.
7. There is no hierarchy and no way to find an item by typing. A person with all modules reads 57 links.
8. The collapse button is at the bottom of the menu, below all the links, and the whole menu scrolls as one piece. With a long menu
   the person has to scroll down to reach it. The owner wants it pinned at the top, always visible.

## 4. The three additions of the owner (16 Dec 2026)

Core, as in the practice above: the tree, the search and the collapse as described here. Company customization: nothing new.
Hiding and reordering stay as decided in section 6. No new security and no feature flag (D-277).

### 4.1 Requirement R1: menu hierarchy

**As built.** One level only: three section headings with links under them (`web/src/components/layout/AppShell.tsx`). An item has a `group`, one of
three values, and no parent (`web/src/components/layout/AppShell.tsx`). Every module item lands in Work (`web/src/components/layout/navVisibility.ts`).

**Required.**

- R1.1 The three section headings stay as they are: Work, Company administration, Platform. They are headings. They do not fold and
  they are not counted as a level.
- R1.2 Under a heading the tree is at most 3 levels deep: module group, sub-group, item. Example: HR > Hiring > Hirings.
- R1.3 The levels come from the records (`parent` and `order`). The shell knows no module by name. A manifest with a fourth level, an
  unknown parent or a loop of parents is refused when the catalog is checked.
- R1.4 Every module gets one group. A sub-group is added only where it helps, as a rule where the module has five items or more.
- R1.5 A group or sub-group is a button that opens and closes it. It is not a link. Enter and Space work on it, and it tells a
  screen reader whether it is open. The items are links, as today.
- R1.6 When a page opens, the groups on the way to it are open and the others are closed. What a person opens or closes by hand lasts
  until the page is reloaded. It is not saved.
- R1.7 A group with no visible item is not drawn. A group with exactly one visible item for this person is drawn as that item, without
  the group, so nobody clicks twice to reach one screen.
- R1.8 An item without a parent is drawn flat, as today. That is every item of a module not yet moved, the platform's own items and
  the process start items.
- R1.9 In the collapsed icon rail there are no groups: the rail shows the person's items as icons, as today.

Proposed tree for the first moved module, stock. The words are proposals for the change task:

| Level 1 | Level 2 | Level 3 |
|---|---|---|
| Warehouse / Склад / Қойма | Operations / Операции / Операциялар | Stock documents, Counts, Quick count |
| | Reports / Отчёты / Есептер | Balances, Movements, Low stock |

The owner's example, HR, when slice 5 moves it (its five items are in `web/src/modules/hr/index.ts`):

| Level 1 | Level 2 | Level 3 |
|---|---|---|
| HR | Hiring | Hirings |
| | Staff records | Employees (HR), Orders, Registers (HR) |
| | Time and payroll | Timesheet |

There is no payroll screen today, only the timesheet. A payroll screen, when it is built, brings its own record into this sub-group.
Until a second item is there, R1.7 draws Timesheet and Hirings directly under HR.

**At 390 px.** The same tree inside the drawer. A group row is at least as tall as a link row (36 px, `components.css`). Long
names wrap to a second line. Nothing scrolls sideways. Opening a group does not close the drawer; opening a page does, as today.

### 4.2 Requirement R2: quick search with filter

**As built.** Nothing. There is no input, no filter and no search function in the menu (`web/src/components/layout/AppShell.tsx`).

**Required.**

- R2.1 One text field in the pinned header of the menu (section 4.4), under the company name and above the tree. It does not scroll:
  it is visible however far the tree is scrolled. Placeholder: "Search the menu" /
  "Поиск по меню" / "Мәзірден іздеу" (proposed words). Search and filter are this one field: typing narrows the tree.
- R2.2 It matches the label in the language the person uses now, the same text the link shows. It matches any part of the label and
  ignores upper and lower case. In Russian, "е" also finds "ё". It does not search the other two languages.
- R2.3 A matching item stays, with all its parents, and the parents are open. A match on a group's name keeps the whole group. A
  section heading with no match is not drawn.
- R2.4 When nothing matches, the menu shows one line: "Nothing found" / "Ничего не найдено" / "Ештеңе табылмады".
- R2.5 It searches only the items this person already has. It runs in the browser and sends no request.
- R2.6 Keyboard: Tab reaches the field. Arrow Down goes from the field to the first shown link, Arrow Up and Arrow Down move between
  shown links. Enter in the field opens the first shown link. Escape clears a non-empty field and does nothing else; with an empty
  field Escape does what it does today (it closes the drawer, `web/src/components/layout/AppShell.tsx`). No global shortcut is added.
- R2.7 A screen reader hears the number of results after the person stops typing.
- R2.8 The text is cleared when a page is opened from the menu. It is not saved. After clearing, the tree is as it was before typing.
- R2.9 In the icon rail there is no room for a field. The rail shows a search icon; pressing it expands the menu and puts the cursor
  in the field.

**At 390 px.** The field is in the same pinned header of the drawer, after the company name, full width of the drawer. It does not
scroll with the tree. It does not take the
cursor by itself when the drawer opens, because the phone keyboard would cover the links.

### 4.3 Requirement R3: collapse of the menu, control in the upper part

**As built. Most of this exists already.**

| Part | Today | Where |
|---|---|---|
| Collapse to an icon-only rail and back | Built, 64 px rail, links keep their names as tooltips | `web/src/components/layout/AppShell.tsx`, `tokens.css`, `components.css` |
| A second way to do it | The divider at the menu's edge, which also changes the width from 200 to 360 px | `web/src/components/layout/AppShell.tsx` |
| Remembered per user | Built. `user_preferences`, key `ui.layout`, field `shell.sidenav.collapsed`; "Reset layout" clears it | `web/src/components/ui/layout/splitEngine.ts`, `web/src/api/preferences.ts`, `web/src/components/layout/AppShell.tsx` |
| Words in en, ru, kk | Built | `web/src/components/ui/layout/layoutMessages.ts` |
| **Where the button is** | **At the bottom, in the menu's footer, after all the links** | `web/src/components/layout/AppShell.tsx` |
| **Is it inside the scrolling part?** | **Yes.** The whole menu, the `aside` at `web/src/components/layout/AppShell.tsx`, is the one scroll container (`height: 100vh; overflow-y: auto`). Company name, links and footer scroll together. When the links are taller than the window, the button is below the visible area | `components.css`, `web/src/styles/base.css` |
| Under 900 px | No rail. The menu is a drawer and the button is hidden | `web/src/components/layout/AppShell.tsx`, `components.css` |

**Required.**

- R3.1 The collapse button moves to the upper part of the menu: in the row of the company name, at its right end, above the search
  field. In the rail it is the first icon at the top. It is moved, not copied: there is no second button in the footer.
- R3.2 It does what it does today, with the same words and the same icon. The divider keeps working.
- R3.3 The state stays where it is kept today: per user, per company, in `ui.layout`. No new setting. A person who collapsed the menu
  finds it collapsed after a reload and on another device. The slice proves both with a test.
- R3.4 **The button is constantly visible.** It is in the pinned header of the menu (section 4.4), outside the part that scrolls. A
  person never scrolls to reach it, in the full menu and in the icon rail, whatever the number of links and wherever the tree is scrolled to.
- R3.5 Sign out, Reset layout, the theme switch and the person's name stay in the footer. The footer is outside the scrolling part too.

**At 390 px** (and everywhere under 900 px, the breakpoint of the design system as built, `web/src/components/layout/AppShell.tsx`). Per the design system
the sidebar becomes a drawer on a phone (`docs/design-system/principles.md`). There is no rail: to collapse a drawer is to close it.
So the same place in the pinned header holds a "Close menu" button, with the words that already exist
(`web/src/components/ui/uiMessages.ts`). Today the open drawer has no close button of its own: the collapse button is hidden
there (`components.css`) and the drawer closes by the dark background, Escape or navigation. Those three keep working, and the
menu button in the top bar still opens the drawer. A collapsed state saved on a desktop does not affect the drawer: the drawer
always shows full labels (`web/src/components/layout/AppShell.tsx`).

### 4.4 The pinned header: only the tree scrolls (owner's clarification, binds R2 and R3)

The menu has three parts, one under the other. The same three parts at 1440 px, in the icon rail and in the drawer at 390 px.

| Part, from the top | What is in it | Scrolls? |
|---|---|---|
| Header | company name, the collapse button (at 390 px: "Close menu"), the search box (in the rail: the search icon) | **No. Pinned** |
| Tree | the section headings, groups and links; with a search text, the matches and their parents | **Yes. This is the only scroll container** |
| Footer | person's name and roles, Sign out, Reset layout, theme | No. Pinned at the bottom |

How, in the existing files: the `aside` (`components.css`) stops scrolling and keeps its height and its column layout; the `nav`
(`web/src/components/layout/AppShell.tsx`) takes the remaining height and gets `overflow-y: auto`. Today the `nav` has `display: contents`
(`web/src/styles/base.css`); that rule is replaced. `components.css` is generated, so the new rules go into `base.css`.

**Is it a small fix today, before the five slices? Yes.** To get only "the collapse button is always visible at the top":

| File | Line | Change | Size |
|---|---|---|---|
| `web/src/components/layout/AppShell.tsx` | `271-283` | cut the button out of the footer and paste it as the first child of the `aside`, after line `233` | 13 lines moved, none written |
| `web/src/styles/base.css` | new rule | `.lf-sidenav__toggle`: `position: sticky`, `top: 0`, a `z-index` and the menu's own background colour | about 6 lines |

That is 2 files and about 20 lines. The existing tests find the button by its test id, not by its place
(`web/src/components/layout/__tests__/AppShell.sidenav.test.tsx`). The fix does not include the search box, the split into three
parts or the "Close menu" button at 390 px: those are slices 3 and 4. **It is not built here and nothing is queued.** If it is taken
first, slice 4 gets smaller by the same lines.

## 5. The slice table: five slices

Each slice is one change task, can be merged alone, and they are merged in this order. File counts and line counts are estimates from
reading the files, tests included, not measurements. A new route also moves a few existing route-count tests.

| Slice | What the user gets | Files | Lines, about |
|---|---|---|---|
| 1. Endpoint and one module moved | nothing visible | 12 | 580 |
| 2. Hierarchy | stock appears as Warehouse > Operations, Reports | 12 | 600 |
| 3. Quick search and filter | the search box pinned over the menu; only the tree scrolls | 9 | 500 |
| 4. Collapse control on top | the collapse button pinned at the top of the menu; "Close menu" in the drawer | 5 | 230 |
| 5. The other modules moved | HR, Assets, Maintenance and the rest appear as groups | 14 | 560 |

In every slice as first designed, if the server's answer failed, the shell drew today's flat lists. **As delivered (T-4711, which deleted the web lists):** a failed answer draws no module item; the shell shows a danger Banner with a Retry, and the platform's own items stay. The search and the collapse do not depend on the answer.

### Slice 1: the endpoint and ONE module moved (no visible change)

A server endpoint `GET /api/v1/me/menu` built from the module manifests, and a shell that reads it. Stock (6 items) is moved. The
records have no `parent` yet, so they draw flat. No database table.

| File | Change | Lines, about |
|---|---|---|
| `lib/letflow/modules/menu.ex` (new) | build the answer: installed modules, their records, permission filter, order | 100 |
| `lib/letflow/modules/module.ex` | the optional manifest part `menu` | 20 |
| `lib/letflow/modules/catalog.ex` | refuse a manifest whose record is incomplete (missing language, permission the module does not know) | 30 |
| `lib/letflow/modules/stock/stock.ex` | the 6 records, labels copied from `navMessages.ts` | 40 |
| `lib/letflow/routers/me.ex` | the route | 25 |
| `lib/letflow/api/authorization.ex` | map the route to the existing permission `MyAccessRead` | 3 |
| `test/letflow/routers/me_menu_routes_test.exs` (new) | server tests | 140 |
| `web/src/api/me.ts` | the call | 10 |
| `web/src/hooks/useMenu.ts` (new) | read the answer, per company | 30 |
| `web/src/components/layout/AppShell.tsx` | use the answer, fall back to today's items | 30 |
| `web/src/components/layout/__tests__/AppShell.menu.test.tsx` (new) | web tests | 120 |
| `docs/bp/platform.json` and `platform.md` | the new route in the process map | 30 |

- **Tests:** a company with stock installed gets the 6 items; without stock, or with stock uninstalled, none; a person without
  `StockRead` does not get the items that need it; another company's modules never appear; with the answer the stock items come from
  it in ru and kk; with a failed answer (as delivered by T-4711: no module item, a Banner with Retry); `navRoleWalk.test.tsx` stays green with the same counts.
- **Stays unchanged:** what every user sees; addresses, pages, permissions, role grants; the other 9 modules, the platform's items,
  the process items; the mobile application.

### Slice 2: the hierarchy

| File | Change | Lines, about |
|---|---|---|
| `lib/letflow/modules/menu.ex` | group records in the answer, groups with nothing visible left out | 60 |
| `lib/letflow/modules/module.ex` | group records in the manifest part | 10 |
| `lib/letflow/modules/catalog.ex` | refuse depth over 3, unknown parent, loop | 40 |
| `lib/letflow/modules/stock/stock.ex` | Warehouse and its two sub-groups, `parent` on the 6 items | 30 |
| `test/letflow/routers/me_menu_routes_test.exs` | server tests | 110 |
| `web/src/hooks/useMenu.ts` | the shape of a group | 15 |
| `web/src/components/layout/NavTree.tsx` (new) | draw the levels, open and close, open the way to the current page, one-item rule | 130 |
| `web/src/components/layout/AppShell.tsx` | draw through `NavTree` | 30 |
| `web/src/styles/base.css` | indent and group row, expanded, rail, drawer | 40 |
| `web/src/components/layout/__tests__/NavTree.test.tsx` (new) | web tests | 110 |
| `web/src/components/layout/__tests__/navRoleWalk.test.tsx` | open the groups before counting; the counts do not change | 15 |
| `docs/bp/platform.json` and `platform.md` | the map | 10 |

- **Tests:** R1.2 to R1.9, one test each: three levels drawn; a fourth level refused on the server; the group of the current page is
  open; a person who sees only Quick count gets it without a group; the rail shows icons without groups; a failed answer draws no module item
  and shows a Banner with Retry (T-4711). At 390 px: screenshots of the drawer with a group open, in en, ru and kk. Browser tests that click a stock link
  in the menu open the group first; the change task finds them with a grep over `web/tests/e2e`.
- **Stays unchanged:** the endpoint's address and permission; all page addresses and permissions; the 9 modules not yet moved, the
  platform's items and the process items (all flat); the collapse; the drawer.

### Slice 3: the quick search and filter

| File | Change | Lines, about |
|---|---|---|
| `web/src/components/layout/navSearch.ts` (new) | pure function: tree and text in, narrowed tree out | 70 |
| `web/src/components/layout/NavSearch.tsx` (new) | the field, the keys, the result count, the search icon in the rail | 110 |
| `web/src/components/layout/AppShell.tsx` | place the field, pass the narrowed tree on | 30 |
| `web/src/components/layout/navMessages.ts` | placeholder, "Nothing found", result count in en, ru, kk | 15 |
| `web/src/styles/base.css` | the split into header, tree and footer with the tree as the only scroll container (section 4.4); the field on the dark menu, expanded, rail, drawer | 40 |
| `web/tests/e2e/side-menu-pinned.spec.ts` (new) | the browser screenshot check below | 35 |
| `web/src/components/layout/__tests__/navSearch.test.ts` (new) | matching: parents kept, group match, case, ё, no match | 80 |
| `web/src/components/layout/__tests__/AppShell.search.test.tsx` (new) | keys, Escape in the drawer, clear after navigation, rail icon, ru and kk | 110 |
| `docs/bp/platform.json` and `platform.md` | the map | 10 |

- **Tests:** R2.2 to R2.9. At 390 px: screenshots of the drawer with a query that matches and one that does not.
- **Acceptance, browser screenshot check with a LONG list:** a menu with more links than fit the window (all groups open, a window
  600 px tall). Scroll the tree to its last link and take a screenshot, at 1440 px and at 390 px with the drawer open. Pass when, without
  any other scrolling: the last link is visible; the search box is visible in the same place as before the scroll; the collapse control
  is visible at 1440 px (in this slice still in the footer, which is pinned from this slice on). A screenshot of the top of the list
  alone does not pass.
- **Stays unchanged:** the server, completely; the links of the tree when the field is empty; permissions; the collapse state.

### Slice 4: the collapse control in the upper part

| File | Change | Lines, about |
|---|---|---|
| `web/src/components/layout/AppShell.tsx` | move the existing button from the footer to the pinned header; "Close menu" in its place under 900 px | 50 |
| `web/src/styles/base.css` | the button in the header: full menu, rail, drawer | 30 |
| `web/tests/e2e/side-menu-pinned.spec.ts` | extend the screenshot check of slice 3: rail, and the control in the header | 60 |
| `web/src/components/layout/__tests__/AppShell.sidenav.test.tsx` | the button is above the first link and only once; state restored from the server's value | 80 |
| `docs/bp/platform.json` and `platform.md` | the map | 10 |

- **Tests:** R3.1 to R3.5; the existing tests N1 to N5 stay green.
- **Acceptance, browser screenshot check with a LONG list:** the same long menu as in slice 3. Scroll the tree to its last link and take a
  screenshot in three states: 1440 px full menu, 1440 px icon rail, 390 px drawer open. Pass when, without any other scrolling: the
  collapse control is visible in the header, above the tree (at 390 px: "Close menu"); the search box is visible under it (in the rail:
  the search icon); pressing the control from this scrolled state collapses the menu (at 390 px: closes the drawer).
- **Stays unchanged:** how collapsing works, the rail's width, the divider, the preference key and the server, the drawer under 900 px,
  the rest of the footer.

### Slice 5: the rest of the modules moved

The nine other modules declare their records and groups, the same way stock did. No new mechanism.

| File | Change | Lines, about |
|---|---|---|
| `lib/letflow/modules/assets/assets.ex` | 6 items, group Assets with sub-groups | 55 |
| `lib/letflow/modules/hr/hr.ex` | 5 items, group HR with Hiring, Staff records, Time and payroll | 55 |
| `lib/letflow/modules/org/org.ex` | 5 items, group Organization | 45 |
| `lib/letflow/modules/maintenance/maintenance.ex` | 4 items, group Maintenance | 35 |
| `lib/letflow/modules/exam/exam.ex` | 4 items, group Exams; "Exam builder" gets its missing ru and kk words | 35 |
| `lib/letflow/modules/catalog_items/catalog_items.ex` | 2 items, group Catalog | 25 |
| `lib/letflow/modules/locations/locations.ex` | 2 items, group Locations | 25 |
| `lib/letflow/modules/codes/codes.ex` | 1 item | 15 |
| `lib/letflow/modules/procurement/procurement.ex` | 1 item | 15 |
| `test/letflow/modules/menu_manifests_test.exs` (new) | every module's records have the address and permission of its item today, and three languages | 130 |
| `web/src/components/layout/__tests__/navRoleWalk.test.tsx` | the walk opens the new groups; same counts for the four roles | 25 |
| `web/src/components/layout/__tests__/AppShell.menu.test.tsx` | a company with all modules: the groups in order, in ru and kk | 80 |
| `docs/bp/platform.json` and `platform.md` | the map | 20 |

- **Tests:** as in the table. Browser tests that click a moved link open its group first.
- **Stays unchanged:** every address, page, permission and role grant; which person sees which item; the platform's own 35 items and the
  process items (still flat); the renderer, the search and the collapse from slices 2 to 4.

**After the five slices (named for scale, not queued):** move the platform's own items to records and delete the three lists in code
(`web/src/components/layout/AppShell.tsx`, the modules' `navItems`, `navMessages.ts` by address); then, when a pilot company asks, the company table and
the admin page "Menu" (hide, reorder).

## 6. Owner decisions

The three decisions of the first version of this page **stand, each with its recommendation**. They are not reopened. The owner's
hierarchy of 16 Dec is the answer to decision 2. No new decision is asked.

**1. Where do the default menu records live?** In the module manifests, and a database table only for what a company changed
(hidden, moved). The other answer, a full copy of all records in every company, would make every menu change a data migration over
all companies.

**2. Should the Work group get one sub-group per module (Warehouse, Assets, Maintenance, HR and so on)?** Yes. **Answered by the owner's
addition of 16 Dec:** a hierarchy, for example HR > Hiring, HR > Payroll. It is requirement R1 and slices 2 and 5.

**3. When does the company administrator get "hide and reorder"?** Later, after the move is finished and only when a pilot company
asks. It is in none of the five slices.
