# The side menu as data: a menu register (design)

Written 16 Dec 2026 by the business analyst (task T-4628), for the owner's question: "How is the side menu organized? As I
understand it should be a register (db table) where we put a record with parameters and the screen function shows the required
items as the required structure. It should be routine."

**Design only. No code is changed and no build task is queued.** Every statement about today was read in the code on the trunk,
commit `d5361519b`. Each one names its file and line.

## The short answer

- You are right about the target. Today there is no menu register. The menu is a list written in code.
- The list is not flat and not untranslated. It has three groups, and its labels exist in English, Russian and Kazakh
  (one label is missing, see 1.6).
- The standard way is: the menu items are records, each module brings its own records, one screen function draws them, and a
  company keeps only its own changes in a table.
- The first step is small: one server endpoint and one module moved over. Nothing changes for the user on that day.

## 1. How the menu works today

### 1.1 Where the items are written

There are three sources. The web shell joins them in the browser.

| Source | What it gives | Where |
|---|---|---|
| The platform's own items | 35 items, each with address, group, English label and permission | `web/src/components/layout/AppShell.tsx:57-116` |
| The modules' items | 36 items in 10 modules, each with address, English label and permission | `navItems` in `web/src/modules/<module>/index.ts` (for example `web/src/modules/stock/index.ts:22-29`); the list of modules is `web/src/modules/registry.ts:26-37` |
| Processes a person can start | one item per active process definition that declares a menu entry and that this person may start | the server answers `GET /api/v1/definitions/startable` (`lib/letflow/routers/definitions.ex:323`, `lib/letflow/definitions/startable.ex:43-48`); the shell turns the answer into items at `web/src/components/layout/startableNav.ts:57-65` |

So one part of the menu is already data from the server: the start items of processes. The rest is code.
There is no menu table in the database.

### 1.2 Groups and order

- There are **three groups**, fixed in code: Work, Company administration, Platform
  (`web/src/components/layout/AppShell.tsx:51-55`). A group with no visible item is not drawn
  (`web/src/components/layout/navVisibility.ts:48-50`).
- A platform item names its group itself (`AppShell.tsx:58-115`).
- **A module item cannot choose a group.** Every module item is put into Work
  (`navVisibility.ts:40`). Even "Asset settings" lands in Work (`web/src/modules/assets/index.ts:39`).
- A process item names a group key; a key the shell does not know goes to Work (`startableNav.ts:42-45`).
- There is no second level: no sub-group per module, no parent item.
- **The developer sets the order.** Platform items: the order of the lines in `AppShell.tsx:57-116`. Then the process items, in
  the order of the definition name (`startable.ex:39`, `AppShell.tsx:222`). Then the module items: modules in the order of
  `registry.ts:26-37`, and inside a module in the order of its own list (`registry.ts:78`).
- A company cannot change the order and cannot hide an item. A user cannot either; a user can only collapse the menu to icons
  or change its width (`AppShell.tsx:144-173`).

### 1.3 Who sees what: the permission filter

- The server tells the browser the permissions of the signed-in person (`GET /api/v1/me/access`,
  `lib/letflow/routers/me.ex:126`).
- **The filter runs in the browser.** An item is shown when the person holds its permission
  (`navVisibility.ts:41-47`, called from `AppShell.tsx:220-227`).
- Two extra rules are in the same place: a platform-only item needs the platform company (`navVisibility.ts:46`), and
  "Import data" needs at least one type the person may import (`navVisibility.ts:45`, `AppShell.tsx:218`).
- One item has a special rule: "Register Tenant" is hidden when the server offers the same thing as a process item
  (`AppShell.tsx:214-215`).
- While the permissions are loading, or if they cannot be read, no item with a permission is shown (`navVisibility.ts:3`).
- The filter is presentation only. The pages and the server check the permission again (`web/src/router.tsx:180` for one page,
  `lib/letflow/routers/approval_rules.ex:32` for its server route).

### 1.4 A module the company has not installed

- **No. A company administrator does not see the items of a module that the company has not installed.**
- The browser asks the server which modules are installed (`GET /api/v1/me/modules`, `web/src/hooks/useInstalledModules.ts:14-15`).
- The server reads the company's own table `tenant_modules` and returns only the rows with status `active`
  (`lib/letflow/routers/me.ex:352-354`, `lib/letflow/modules/installs.ex:133-139`).
- The shell takes the items of those modules only (`registry.ts:66-79`, `AppShell.tsx:217`).
- Typing the address of such a page gives "not found" (`web/src/components/routing/ModuleGuard.tsx:27-28`).
- An exception to notice: a platform item that belongs to a module's subject is not tied to the module. "Time codes" is an HR
  subject, but it is a platform item with no module condition (`AppShell.tsx:91`), so an administrator with the permission sees
  it without the HR module.

### 1.5 Install and uninstall

- **Install:** the new row in `tenant_modules` makes the module's items appear. The install page tells the browser to read the
  list of modules again (`web/src/pages/admin/moduleLifecycle/ModuleUninstallPage.tsx:81`, `:122`). No menu record is written.
- **Uninstall:** the row is kept and its status becomes `uninstalled` (`installs.ex:183-191`). The items disappear for the same
  reason as in 1.4. Reactivating brings them back (`installs.ex:204`). Uninstall is switched off by default
  (`installs.ex:159-160`).
- **A new menu item for an existing module needs a code change and a new release of the web application.** This is the main
  difference from what you expect.

### 1.6 Labels and languages

- A module writes its label as an English word (`web/src/modules/types.ts:12`).
- **The menu is translated anyway.** One file holds the words of every item in en, ru and kk, looked up by the item's address
  (`web/src/components/layout/navMessages.ts:20-258`, used at `AppShell.tsx:248-250`). The group names are in the same file
  (`navMessages.ts:22`, `:101`, `:180`).
- An address with no line in that file is shown with the English word (`navMessages.ts:262`).
- **One item has no line today:** "Exam builder" (`web/src/modules/exam/index.ts:37`). A Russian or Kazakh user sees it in English.
- So a module's words are kept outside the module, in a platform file that must be edited for every new item.
- Process items bring their own three labels from the definition (`lib/letflow/definitions/entry.ex:43`, `startableNav.ts:61`).

### 1.7 Icons

- Icons are a third list, again by address (`web/src/components/layout/navIcons.tsx:10-41`).
- An address with no icon shows the first letter of its label (`navIcons.tsx:47-55`).
- All process items share one icon (`navIcons.tsx:46`).
- Today 9 of the 35 platform items and 35 of the 36 module items have no icon and show a letter. Three lines of the icon list
  name addresses that are no longer in the menu (`/stock`, `/stock/journal`, `/assets`; `navIcons.tsx:38-40`).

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

- What a module brings is declared in its manifest (`lib/letflow/modules/module.ex:137-160`, permissions and route rules today).
  **Reused:** menu records become one more optional part of the manifest.
- Whether a module is on for a company is one row in `tenant_modules` (`lib/letflow/modules/tenant_module.ex:28-39`,
  `installs.ex:133-139`). **Reused:** the same row decides whether the module's items are in the menu. No second switch.
- Install and uninstall write that row and nothing else is needed (`installs.ex:183`, `:395`). **Reused:** no menu rows are
  written or deleted at install or uninstall.
- The approval rules keep **only the company's changes**: no row means the default, the table starts empty
  (`priv/repo/migrations/20261115200001_create_approval_rule_settings.exs:3-6`, `:23-35`). **Reused:** the table of hidden and
  moved items has the same shape.
- The approval rules have one admin page as list and detail panel, with its own permission
  (`web/src/pages/admin/approval-rules/ApprovalRulesPage.tsx:117`, `web/src/router.tsx:180`). **Reused:** the later "Menu" page of
  the company administrator follows it.
- The approval rules write an audit line for every change (`lib/letflow/approval_rules.ex:219`). **Reused:** hiding or moving an
  item writes one too.
- The approval rules demand a typed reason for a change, because they weaken a control (`lib/letflow/routers/approval_rules.ex:9`).
  **Deviates because** hiding a menu item weakens no control: access does not change. No reason is asked.
- The module registry is read by the browser as a list of module ids only, and the browser knows the items itself
  (`lib/letflow/routers/me.ex:352-356`, `registry.ts:74-79`). **Deviates because** that is the gap itself: with a register the
  server must answer the items, not only the module ids.
- Also already here: process menu entries with labels in three languages and a group, answered by the server per person
  (`lib/letflow/definitions/entry.ex:10-14`, `startable.ex:43-58`). **Reused:** the same label shape and the same rule that an
  item the person may not use is absent from the answer.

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

On the rule "a human = a process, no human = a function": drawing the menu is a system function. Hiding an item is one settings
form with no routing and no waiting. Neither is a business process. No register or ledger posting is involved.

## 3. The gap

1. Menu items are written in the web application's code. A new item needs a web release.
2. One item is described in up to three places: its address and permission (module or shell), its words (`navMessages.ts`), its
   icon (`navIcons.tsx`). They drift: one label and most icons are missing today.
3. A module cannot say which group its items belong to. All 36 module items go into one flat group, Work.
4. No item has an order number. The order is the order of lines in code.
5. The module manifest on the server knows nothing about the menu, and no endpoint answers "the menu of this person".
6. A company administrator cannot hide or reorder anything.

## 4. The smallest first slice

**Idea:** a server endpoint `GET /api/v1/me/menu` built from the module manifests, and a web shell that reads it and falls back to
today's list. Move **one module, stock (6 items)**, to prove the whole path. No database table yet.

What it does:
- The manifest gets an optional part `menu`: the records of 2.2 (without `visible`, which belongs to the later company table).
- The stock manifest declares its 6 items, with the labels copied from `navMessages.ts`.
- The endpoint answers the items of the installed modules that declare a menu, filtered by the person's permissions.
- The shell asks the endpoint once. For a module that the answer covers, it draws the answered items. For everything else, and
  whenever the answer fails, it draws what it draws today.

| File | Change | Lines, about |
|---|---|---|
| `lib/letflow/modules/menu.ex` (new) | build the answer: installed modules, their records, permission filter, order | 100 |
| `lib/letflow/modules/module.ex` | the optional manifest part `menu` | 20 |
| `lib/letflow/modules/catalog.ex` | refuse a manifest whose record is incomplete (missing language, permission the module does not know) | 30 |
| `lib/letflow/modules/stock/stock.ex` | the 6 records | 40 |
| `lib/letflow/routers/me.ex` | the route | 25 |
| `lib/letflow/api/authorization.ex` | map the route to the existing permission `MyAccessRead` | 3 |
| `test/letflow/routers/me_menu_routes_test.exs` (new) | server tests, below | 140 |
| `web/src/api/me.ts` | the call | 10 |
| `web/src/hooks/useMenu.ts` (new) | read the answer, per company | 30 |
| `web/src/components/layout/AppShell.tsx` | use the answer, fall back to today's items | 30 |
| `web/src/components/layout/__tests__/AppShell.menu.test.tsx` (new) | web tests, below | 120 |
| `docs/bp/platform.json` and `platform.md` | the new route in the process map | 30 |

**Size: about 12 files and 580 lines, about half of it tests.** An estimate from reading the files, not a measurement. A new route
also moves a few existing route-count tests, a handful of lines each.

**What stays unchanged:**
- what every user sees, on the day it is merged;
- all addresses, pages, permissions and role grants;
- the platform's 35 items, the other 9 modules' items and the process items;
- the three groups and the current order;
- the mobile application.

**No feature flag and no new security** (D-277): the endpoint is a read of the caller's own menu under a permission every signed-in
person already holds, and every page keeps its own checks.

**How it is tested:**
- server: a company with stock installed gets the 6 items; a company without stock gets none; an uninstalled stock gives none; a
  person without `StockRead` does not get the items that need it; another company's modules never appear in the answer;
- web: with the answer, the stock items come from it in ru and kk; with a failed answer, the menu is exactly today's;
- regression: the existing test that opens every menu link for four roles stays green with the same counts
  (`web/src/components/layout/__tests__/navRoleWalk.test.tsx:74`).

**After the slice, in this order (named for scale, not queued):** move the other 9 modules and the platform items and delete the
three lists in code; then sub-groups; then the company table and the admin page "Menu" (hide, reorder).

## 5. Owner decisions

**1. Where do the default menu records live?**
- **Recommended: in the module manifests, and a database table only for what a company changed** (hidden, moved).
- The other answer: every record is a row in a table in every company, written at install. It is the most literal "register
  table". Its cost: every new, renamed or moved item becomes a data migration over all companies, and each module upgrade must
  merge its rows with what the company edited. Rough guess: the first slice doubles in size, and every later menu change stays
  more expensive.

**2. Should the Work group get one sub-group per module (Warehouse, Assets, Maintenance, HR and so on)?**
- **Recommended: yes, as the step right after all modules are moved.** Today a company with all modules gets every module item
  in one flat list; the test administrator's menu has 57 links (`navRoleWalk.test.tsx:74`).
- The other answer: keep the three flat groups. It costs nothing to build. The list gets longer with every module, and HR alone
  has just added five items.

**3. When does the company administrator get "hide and reorder"?**
- **Recommended: later, after the move is finished and only when a pilot company asks.** Roles already hide what a person may
  not use.
- The other answer: build it now with the move. It adds a table, two routes, a permission and an admin screen. Rough guess:
  about as much work again as the first slice, twice over, before any company has asked for it.
