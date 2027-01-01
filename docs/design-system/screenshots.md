# Screenshots and the screen harness (task S0d)

Screens are looked at before review (skill `letflow-design-system`, rule 8). The harness renders a named screen
with fixture data, without login or a backend; `web/scripts/screenshot.sh` photographs it with headless Firefox.

## The harness route

`/__harness/<screen>?theme=light|dark&lang=en|ru|kk&state=default|empty|loading|error` in the Vite dev server.
An unknown value falls back to `light`, `en`, `default`; an unknown screen lists the registered ones.

- **Dev only.** `router.tsx` adds the route inside `import.meta.env.DEV`, a build-time constant, so the production
  bundle has neither the route nor the `web/src/dev/harness/` modules. `web/src/dev/harness/__tests__/harness.build.test.ts`
  builds the app (as `npm run build` does) and fails if any built file contains a harness string.
- **Data seam.** While a harness screen is mounted `window.fetch` is answered from the screen's fixture routes
  (`fixtureFetch.ts`); the screen, the API client and the query layer are the production code. `loading` never
  answers, `error` answers 500, `empty` and `default` are what the fixture's `reply(state)` returns. A request no
  fixture matches gets 404 and a console warning. The real `fetch` comes back on unmount.
- **Theme and language.** `data-theme` and `lang` are set on `<html>` only; the stored theme (`lf-theme`) is not
  written. A screen that has its own i18n provider reads `lang` in its `render({ lang, state })`; screens that
  resolve the locale from `navigator.languages` ignore it until they are given the harness language.
- **Router.** The app's router is already mounted, so the harness gives the screen's location to `<Routes location>`
  instead of nesting a second router. `initialPath` is the URL the screen expects (`/verify/demo-handle`),
  `routePattern` its route (`/verify/:handle`).
- **Ready signal.** `firefox --screenshot` fires on the page's load event. In the dev server only,
  `harnessGatePlugin` (`web/vite.config.ts`) adds a hidden iframe to harness pages whose document is held until
  the harness reports it has drawn and its fixture requests have settled (`readySignal.ts`; 3 s cap for the
  never-answering loading state, 10 s cap on the server).

## The frame around a screen

A screen is drawn inside the real frame of the product (`AppShell`: side menu, top bar, content column), so a shot
shows what a user sees. The width of the column is the one the page declares (`PageTypeDeclaration`), as in the
product. So a fixture renders the page itself: it adds **no** `<main className="lf-content">` of its own.

- The frame is signed in as a tenant administrator (`HarnessFrame.tsx`). A screen's own `AuthContext` and
  `AccessStateProvider` apply to its page, not to the side menu. No module items are in the menu unless the screen
  brings its own frame.
- The frame's reads (menu, notifications, preferences) are answered "nothing to show" (`frameRoutes.ts`) unless a
  route of the screen matches first. They ignore `?state=`.
- `frame: 'own'` on a screen: it mounts `AppShell` itself (for example to choose the access set of the menu).
- `frame: 'none'` on a screen: the real page has no frame (the public pages: sign-up, certificate check), or the
  screen is a component showcase that draws its own top bar (`topbar-language`, `stock-r7-banner-menu`).
- The menu does not mark the current page: the harness address is not the page's address.
- The Playwright specs do not use the frame: `playwright.config.ts` sets `lf.harness.bare` in localStorage, and a
  screen is then drawn in the plain page column, at the window width the spec chose.

## Adding a screen

Define the screen in the fixture file of its module (`web/src/dev/harness/fixtures/<name>.tsx`): the entry carries
`name`, `initialPath` / `routePattern` if it reads route params, `routes` (the API calls it makes, with a reply per
state) and `render`. Register it in the file of the module (`web/src/dev/harness/screens/<module>.ts`), one file per
module (`hr`, `stock`, `assets`, `maintenance`, `org`, `codes`, `catalog`, `locations`, `exam`, `procurement`,
`platform`, `core`): that file takes one line, `...yourScreens`. The registry
(`web/src/dev/harness/registry.tsx`) only joins the modules, so a new screen of a module touches the files of that
module alone (the fixture file that draws it and the file of the module that registers it) and no other screen task
edits one file with it. The test of the registry (`web/src/dev/harness/__tests__/registryScreens.test.ts`) derives
the population of the screens from the fixtures, so a screen added later needs no change there. The harness lists
the screens grouped by module, in the order of the index (`web/src/dev/harness/screens/index.ts`). Worked example:
`verify-certificate`
(`VerifyCertificatePage`, a public page that reads `GET /api/public/certificate/:handle`), defined in
`web/src/dev/harness/fixtures/publicPages.tsx` and registered by `web/src/dev/harness/screens/core.ts`. Fixture
data is plain invented data: no real names, ids or secrets.

Registered screens: `verify-certificate`; `org-legal`, `org-sites`, `org-units`, `org-positions`, `org-employees` (S1, S2, `web/src/dev/harness/orgFixtures.tsx`: the org module screens with an auth and access stub; in the default state the harness opens one record in the detail panel). A fixture route's `reply(state, path, body)` gets the parsed JSON request body, so one fake `POST /api/v1/entities/query` can answer by `entity_type`.

## Taking screenshots

```
web/scripts/screenshot.sh <screen> <out.png> [width] [height]    # 1440x900 by default
LF_SHOT_THEME=dark LF_SHOT_LANG=ru LF_SHOT_STATE=empty web/scripts/screenshot.sh <screen> out.png 390 844
web/scripts/screenshot.sh --all <screen> [state]                 # 1440 and 390 x light, dark x en, ru, kk
web/scripts/screenshot.sh --all-list <screen> [state]            # a list screen: 2133 px instead of one dark 1440
```

`--all` writes `<screen>-<lang if not en>-<theme>-<width>.png` into `$TEAM_TASKDIR/shots/` (`./shots` when the
variable is unset): 12 files, for example `verify-certificate-ru-dark-390.png`.

`--all-list` is for a list screen. It writes 12 files too: `<screen>-light-2133.png` (2133x1200, light, English)
takes the place of `<screen>-ru-dark-1440.png`.

The script starts `vite` on a free port, waits (60 s) until it answers, runs Firefox with
`--headless --no-remote --profile <fresh temp dir>` (never the default profile; the owner's Firefox is running) under
`timeout 90`, then stops the dev server (its whole process group) and removes the temp profile, also on failure or
interrupt. One Firefox at a time. It installs nothing; `npm ci` in `web/` must have been run. Read the PNGs with the
file-reading tool and compare with the style guide before review.

## Where a picture set lives

A picture set is the evidence of a screen change: the frames of the screens that changed, taken with the tool above.
The pictures are run output, not a source of this repository: they are kept in the task folder of the task that took
them (`$TEAM_TASKDIR/shots/`, the folder the tool writes into) and are NOT committed here. That is the rule of
`.gitignore` ("test evidence ... is run output, not a baseline") and of `docs/design-system/gate-a-style-check.md`
("they are kept in the task folder, not in the repo"), and the requirements ask for a picture set the same way (REQ-866
criterion 4: the matrix of the design-system rules "is in the task folder with its STATE-TABLE.md").

What the repository keeps is the record of the set: the screens, the frames and where the set lies.

| Set | The screens | The frames | Where the set lies |
|---|---|---|---|
| The reworded screens of T-5435 (the words and the errors) and the screens of the module of the places, of the register of the assets and of the balances of the stock (T-5670, 2 Jan 2027) | the 25 harness screens of the state table of the task | 12 each: 1440 and 390 px, light and dark, en, ru and kk; a list screen takes the 2133 px frame of the real frame with the side menu in the place of the dark Russian 1440 frame | the task folder of the team instance, `state/tasks/T-5670/shots/`: 300 PNG and the index `shots/STATE-TABLE.md` |
| The maintenance screens of the pickers of T-5408 (REQ-970 slice D: the meters, the orders, the calendar, the assign dialog, the order form, the plan and the request form) (T-5677, 2 Jan 2027) | the 9 harness screens of the state table of the task | 12 each: 1440 and 390 px, light and dark, en, ru and kk; the list of the work orders takes the 2133 px frame of the real frame with the side menu in the place of the dark Russian 1440 frame | the task folder of the team instance, `state/tasks/T-5677/shots/`: 108 PNG and the index `shots/STATE-TABLE.md` |
