defmodule Letflow.Modules.Module do
  @moduledoc """
  The module contract (REQ-400, `docs/migration/decisions/0039-platform-module-solution-layering.md`
  D4; design `lib/letflow/design/req400-module-behaviour-catalog.md` §1).

  ## File placement (D3)

  This file is **core** code, not a module — it lives at
  `lib/letflow/modules/module.ex`, one level, no subdirectory. It is the
  behaviour a module's own entry file (`lib/letflow/modules/<id>/<id>.ex`)
  implements; it is not itself an example of the file-level core/module split
  D3 draws. Only `Letflow.Modules.Catalog` is core code permitted to
  reference a specific module's entry file by name (D3's xref limitation) —
  this file must never be edited to name a concrete module.

  ## Contract summary (D4)

  * `manifest/0` — **required**. Every entry module must implement it; a
    module with no `manifest/0` is not a valid entry module. Returns the
    exact map shape `t:manifest/0` below.
  * `router/0` — **optional**. Returns the `Plug.Router`-implementing module
    itself (a `module()`, not a started process) that the platform mounts
    under `/api/v1/modules/<id>/…`. REQ-400 defines only the shape; mounting
    it is REQ-403's job.
  * `on_install/2` — **optional**. Receives `prefix` (the tenant's schema
    prefix, threaded the same way every other tenant-scoped call in this
    codebase threads it, per `docs/agents/instructions/security-invariants.md`
    INV-1) and `settings` (the module's settings map at install time).
    Returns `:ok` or `{:error, term()}`. Runs inside the install transaction
    after the module's pack is installed (D4) — REQ-400 defines only the
    callback's own contract, not the transaction that calls it (REQ-402).

  * `on_install/3` — **optional** (decision 0052 D3, GH 2531). Receives `prefix`,
    `settings` and `ctx`, a `Letflow.Modules.InstallContext` struct (GH 2541) with
    `actor_id` (the installer's user id), `rationale` (the installer-supplied,
    non-blank text; the router never synthesises one), `tenant_prefix` and
    `pack_entity_definition_ids` (`%{name => id}`, the entity definitions this
    install's own pack inserted). For modules whose `on_install` activates and promotes their own
    entity definitions (0052 D2), which needs an activator and a rationale. Preferred
    over `on_install/2`: when a module exports both, ONLY `on_install/3` runs.

  * `ensure_seeds/2` — **optional**. Receives `prefix` and a map with `actor_id`. Runs inside
    upgrade and repair transactions. Creates missing install seeds only, auditing every insertion;
    must preserve existing rows and never delete or write tenant business data. Packed definitions
    and entity tables are handled by the shared ensure step, not by this hook.

  `ensure_seeds/2`, `router/0`, `on_install/2`, `on_install/3` and `owned_setting_keys/0` are declared
  `@optional_callbacks` — Elixir's `@callback`/`@optional_callbacks` machinery auto-generates
  `behaviour_info/1`, so no separate introspection function is written here.
  """

  @typedoc """
  One entry of a manifest's `route_policies` list: an HTTP method (upper-case
  string, e.g. `"GET"`), a path pattern relative to the module's own mount
  `/api/v1/modules/<id>` (does not repeat that prefix), and the permission
  atom required to reach it.
  """
  @type route_policy :: {method :: String.t(), path_pattern :: String.t(), permission :: atom()}

  @typedoc """
  One `:write_handlers` entry (GH #2590 / REQ-501): `name` matches
  `^[a-z][a-z0-9_]{0,63}$`; `function` is `{module, fun}` with `module`
  STRICTLY nested under the entry module (never the entry module itself) and
  `fun` exported with arity 3; `targets` is non-empty, distinct and a subset of the same manifest's `:manages_entity_types`;
  `args` declares argument names (and whether each is required) only.
  """
  @type write_handler_spec :: Letflow.Modules.WriteHandlerSpec.t()

  @typedoc """
  One `:menu` entry (T-4630, `docs/bp/platform-side-menu.md` section 2.2): a default item of the
  side menu that the module brings. `key` is `<module id>.<name>` and never reused, `order` its
  place among the module's items (in steps of 10), `label` the words under `"en"`, `"ru"` and
  `"kk"`, `route` the address of the screen, `permission` the atom a person needs to see the item:
  one of the same manifest's `:permissions`, a core permission, or a permission of a module tied
  to it by `depends_on` (T-4634). Presentation only.

  The same list holds the groups (T-4631, slice 2): a group has `key`, `order` and `label` and no
  `route` and no `permission`. An item or a group may name the `key` of a group of the same
  manifest in `parent`; without it the record sits directly under the section heading.
  """
  @type menu_record ::
          %{
            required(:key) => String.t(),
            required(:order) => pos_integer(),
            required(:label) => %{String.t() => String.t()},
            required(:route) => String.t(),
            required(:permission) => atom(),
            optional(:parent) => String.t()
          }
          | %{
              required(:key) => String.t(),
              required(:order) => pos_integer(),
              required(:label) => %{String.t() => String.t()},
              optional(:parent) => String.t()
            }

  @typedoc """
  The manifest map shape every entry module's `manifest/0` must return
  (design §1.3). Field semantics:

    * `:id` — the module's own id string (e.g. `"fixture"`, `"exam"`).
    * `:version` — a strict semver 2.0.0 string (`Letflow.Modules.Catalog` rule 15).
    * `:depends_on` — other module ids this module requires installed first.
    * `:pack` — a path to the module's solution-pack document, or `nil`.
    * `:permissions` — the permission atoms this module declares and owns.
    * `:role_grants` — `%{role_atom => [permission_atom]}`, restricted to
      atoms this module itself declares in `:permissions` and to role atoms
      already known to `Letflow.Api.Authorization.roles/0`.
    * `:required_roles` — advisory only (0029 §2); stored, not enforced.
    * `:settings_schema` — a JSON-Schema-shaped map describing the module's
      configurable settings, or `nil` if it has none.
    * `:route_policies` — see `t:route_policy/0`.
    * `:manages_entity_types` — **optional**; entity type names this module owns;
      the install step stamps `managed_by` on them (0050 D7, REQ-496). Absent
      means `[]`. Each name must match `^[a-z][a-z0-9_]{0,63}$`.
    * `:non_extensible_entity_types` - **optional** (REQ-550, decision 0067 OP-1, slice I6); the
      types this module keeps for itself: a tenant may not add `x_` fields to them. Every name must
      also be in `:manages_entity_types`. Absent means every managed type of the module is
      extensible. Not part of the manifest hash: closing a type changes no installed definition.
    * `:widens_grants` — **optional**; `[{role_atom, permission_atom}]`
      declaring a NARROWING (a role losing one of this module's atoms) in this
      version, matched exactly by `mix letflow.permission_matrix --check`
      (GH #2586 / REQ-498, decision 0055 D7). Never authorises a widening.
      Absent means `[]`; clear it at the next version bump.
    * `:grants_widening` — **optional** (T-2239 / D-161, decision 0055 D7 amendment);
      `[{role_atom, permission_atom, version, decision}]`, a signed exception to the
      refusal of a `role_grants` widening of a role already in the permission-matrix
      baseline. EXACT pairs only; the permission must be this module's own and granted
      to that role in `role_grants`; `version` must equal the module's version for
      `mix letflow.permission_matrix --check` to honour it (a stale entry is inert);
      `decision` is `D-<n>`. Reported as a core change (SECURITY-REVIEWER banner). Not a
      general switch: any widening not named here stays refused. Absent means `[]`.
    * `:write_handlers` - **optional** (GH #2590 / REQ-501, decision 0054 D4);
      see `t:write_handler_spec/0`. Absent means `[]`. Registration is manifest
      data only, resolved by `Letflow.Modules.Catalog.write_handler/2`. The
      manifest hash (`Letflow.Modules.ManifestHash`) covers `id`, `version`,
      `manages_entity_types` and the handler declarations but NOT handler code:
      bump `:version` whenever handler code changes.
    * `:scope_declarations` - **optional** (REQ-518, decision 0051 D6; design
      `lib/letflow/design/req518-compiler-scope-filter.md` 3.2); `%{entity_type_name =>
      {:column, field_name} | :tenant_wide}`. Absent means none. Read by
      `Letflow.Entities.ScopeDeclaration` only. Production modules may declare only types in
      their own `:manages_entity_types` (`Catalog` rule 11). The manifest hash covers it only
      when present.
    * `:import_functions` - **optional** (GH #3602 / REQ-651, decision 0077 D5); a list of
      `%{entity_type: name, function: atom}` literal maps, one per managed type the module imports
      from a file. `function` is an arity-3 function `f(prefix, entry, ctx)` exported by the entry
      module itself (`Catalog` rule 14). Resolved by `Letflow.Modules.Catalog.import_function/2`
      and called by `Catalog.call_import_function/5`. NOT part of the manifest hash (it holds
      code, not definitions).
    * `:reminder_function` - **optional** (REQ-754 criterion 2); a `{module, function}` literal
      pair naming the function the platform calls to let this module remind its tenants, e.g.
      `{Letflow.Modules.Assets.Reminders, :sweep}`. The module is the declaring module itself or a
      module under its namespace; the function is exported with arity 2 and is called as
      `function(prefix, now)`. Resolved by `Letflow.Modules.Catalog.reminder_function/1` and called
      by `Letflow.Scheduler.ModuleReminderSweep`. NOT part of the manifest hash (it holds code,
      not definitions).
    * `:reference_targets` - **optional** (REQ-636, decision 0070 slice C); a list of managed entity
      types of this module (each also in `:manages_entity_types`) that a field of a tenant-owned record
      type may refer to by record id. The module must export `lookup/2` and `active?/2`. Rule 19 of
      `Catalog.validate/2`; hashed only when present.
    * `:dictionary_fields` - **optional** (T-4788); a list of `%{entity_type: name, field: name,
      dictionary: code}` maps naming the managed-type fields that hold a value of a reference
      dictionary. Rule 21 of `Catalog.validate/2`; read by `Letflow.Dictionaries.usage/1`. Not part of the
      manifest hash.
    * `:ledger` - **optional** (REQ-684, decision 0073); `%{registration_name => registration}`, the
      ledgers the module registers (fixed ledger ids, slots, causes, permissions, policy). Validated by
      `Letflow.Modules.LedgerRegistration` (`Catalog` rule 18); read by `Catalog.fetch_ledger/2`. The
      manifest hash covers it only when present.
    * `:min_upgradable_from` - **optional** (GH #3578 / REQ-640, decision 0055 D1); a strict semver
      string not higher than `:version`. Absent means the module's own `:version` (no older version
      is upgradable). Not part of the manifest hash.
    * `:min_data_version` - **optional** (decision 0055 D5, GH #T-1548 / RU-S3); a strict semver string
      not higher than `:version` nor lower than `:min_upgradable_from`. The lowest stored tenant data
      version this build serves through `Letflow.Routers.Modules`; below it the mount answers 503
      `module_upgrade_required`. Absent means no lower bound. Not part of the manifest hash.
    * `:migrations` - **optional**; an ordered list of `Letflow.Modules.Step` structs. Absent means
      `[]`. Not part of the manifest hash. Chained by `Letflow.Modules.Catalog.upgrade_path/3`.
  """
  @type manifest :: %{
          required(:id) => String.t(),
          required(:version) => String.t(),
          required(:depends_on) => [String.t()],
          required(:pack) => String.t() | nil,
          required(:permissions) => [atom()],
          required(:role_grants) => %{atom() => [atom()]},
          required(:required_roles) => [String.t()],
          required(:settings_schema) => map() | nil,
          required(:route_policies) => [route_policy()],
          optional(:manages_entity_types) => [String.t()],
          optional(:non_extensible_entity_types) => [String.t()],
          optional(:widens_grants) => [{atom(), atom()}],
          optional(:grants_widening) => [{atom(), atom(), String.t(), String.t()}],
          optional(:write_handlers) => [write_handler_spec()],
          optional(:scope_declarations) => %{String.t() => {:column, String.t()} | :tenant_wide},
          optional(:document_org_resolver) => module(),
          optional(:extension_points) => [extension_point()],
          optional(:import_functions) => [%{entity_type: String.t(), function: atom()}],
          optional(:reminder_function) => {module(), atom()},
          optional(:ledger) => %{String.t() => map()},
          optional(:reference_targets) => [String.t()],
          optional(:menu) => [menu_record()],
          optional(:dictionary_fields) => [
            %{entity_type: String.t(), field: String.t(), dictionary: String.t()}
          ],
          optional(:min_upgradable_from) => String.t(),
          optional(:min_data_version) => String.t(),
          optional(:migrations) => [Letflow.Modules.Step.t()]
        }

  @typedoc """
  An extension point a module version declares in its own process definitions (REQ-574, decision
  0071 D9 slice X1). String keys throughout; `kind` is `"script_step"` and `site.position`
  `"after"` in X1. The optional manifest key `:extension_points` holds a list of these (absent =
  `[]`); `Letflow.Modules.Catalog.validate/2` rule 13 checks the shape, kind and name uniqueness.
  The key is not part of the manifest hash surface in X1.
  """
  @type extension_point :: %{
          String.t() => term()
        }

  @callback manifest() :: manifest()
  @callback router() :: module()
  @callback on_install(prefix :: String.t(), settings :: map()) :: :ok | {:error, term()}

  @typedoc """
  The install context passed to `on_install/3` (0052 D3; a struct since GH 2541, see
  `Letflow.Modules.InstallContext`): the installer, the installer-supplied rationale
  (verbatim), the tenant prefix, and the entity definitions this install's own pack
  inserted, `%{name => id}` (0052 D6: the only ones `on_install/3` may activate;
  `%{}` for a module without a pack).
  """
  @type install_ctx :: Letflow.Modules.InstallContext.t()

  @callback on_install(prefix :: String.t(), settings :: map(), ctx :: install_ctx()) ::
              :ok | {:error, term()}

  @doc """
  Additive, idempotent seeds shared by install and the ensure step (`Letflow.Modules.EnsureSeeds`: upgrade, boot, the ensure-seeds route). Must never overwrite or
  delete tenant rows. Each inserted row must be audited. Does not activate packed definitions.
  """
  @callback ensure_seeds(String.t(), map()) :: :ok | {:error, term()}

  @doc """
  The setting keys this module writes ITSELF, through its own setter (a setter that audits the
  change). The generic module-settings route (`PUT /api/v1/tenant/modules/:module_id/settings`)
  refuses those keys and keeps their stored value, so the module's own setter is their only
  writer (owner rule 15 Dec 2026: one way to do a thing). A module with no such setter declares
  none (the list is empty).
  """
  @callback owned_setting_keys() :: [String.t()]

  @typedoc """
  The template names a module's print builder supplies for a form (T-5364): `employee` and
  `document` are offered in the field picker under those groups, `older` names still fill an
  uploaded template but are not listed (one name per fact). A name may also be a data name of the
  form's layout; `employee` then only moves it into the Employee group.

  A form printed from a shipped Word template (T-5358) has no layout, so the module also gives
  `:fields` (the names that print an empty line when unset) and `:signatures`
  (`%{"key" => .., "parts" => [..]}`, the names `sig.<key>.<part>`), and `:sentences`: the names
  that are a whole sentence, so an unset one leaves its paragraph out instead of an empty line.
  """
  @type print_names :: %{
          required(:employee) => [String.t()],
          required(:document) => [String.t()],
          required(:older) => [String.t()],
          optional(:fields) => [String.t()],
          optional(:signatures) => [map()],
          optional(:sentences) => [String.t()]
        }

  @doc "The template names this module supplies for `form`; `nil` for a form it does not print."
  @callback print_names(form :: String.t()) :: print_names() | nil

  @optional_callbacks ensure_seeds: 2,
                      print_names: 1,
                      router: 0,
                      on_install: 2,
                      on_install: 3,
                      owned_setting_keys: 0

  @doc """
  Compile-time manifest declaration macro — opt-in syntactic sugar that
  generates `def manifest/0` **and** checks at compile time that every
  atom appearing in `role_grants` values is also declared in `permissions`.

  ## Usage

      import Letflow.Modules.Module, only: [defmanifest: 1]

      defmanifest(
        id: "my_module",
        version: "0.1.0",
        depends_on: [],
        pack: nil,
        permissions: [:MyRead, :MyWrite],
        role_grants: %{TASK_WORKER: [:MyRead]},
        required_roles: [],
        settings_schema: nil,
        route_policies: [{"GET", "/items/:id", :MyRead}]
      )

  This is exactly equivalent to writing `def manifest/0` by hand, except
  that any atom listed in `role_grants` but absent from `permissions` raises
  a `CompileError` at the call site during compilation rather than failing
  at test-time in `Catalog.validate/1`.

  ## Argument contract

  `fields` must be a keyword list **literal** at the call site. Required
  keys and their expected value shapes mirror `t:manifest/0`:

  | Key | Expected literal type |
  |---|---|
  | `:id` | `String.t()` literal |
  | `:version` | `String.t()` literal |
  | `:depends_on` | `[String.t()]` literal list |
  | `:pack` | `String.t()` literal or `nil` |
  | `:permissions` | `[atom()]` literal list |
  | `:role_grants` | `%{atom() => [atom()]}` literal map |
  | `:required_roles` | `[String.t()]` literal list |
  | `:settings_schema` | `map()` literal or `nil` |
  | `:route_policies` | `[{String.t(), String.t(), atom()}]` literal list |
  | `:widens_grants` (optional) | `[{atom(), atom()}]` literal list (narrowing declarations, GH #2586) |
  | `:grants_widening` (optional) | `[{atom(), atom(), String.t(), String.t()}]` literal list (signed widening exceptions, T-2239 / D-161) |
  | `:write_handlers` (optional) | `[t:write_handler_spec/0]` literal list of `Letflow.Modules.WriteHandlerSpec` structs; `function: {Mod, :fun}` with full aliases (GH #2590) |
  | `:scope_declarations` (optional) | `%{String.t() => {:column, String.t()} | :tenant_wide}` literal map (REQ-518) |
  | `:document_org_resolver` (optional) | module atom implementing `Letflow.Documents.OrgResolver` (REQ-542); at most one module may declare it |
  | `:extension_points` (optional) | `[t:extension_point/0]` literal list of string-keyed maps (REQ-574); rule 13 of `Catalog.validate/2` |
  | `:non_extensible_entity_types` (optional) | `[String.t()]` literal list of managed type names the module keeps for itself (REQ-550, decision 0067 OP-1); rule 22 of `Catalog.validate/2` |
  | `:import_functions` (optional) | `[%{entity_type: String.t(), function: atom()}]` literal list (REQ-651); rule 14 of `Catalog.validate/2` |
  | `:reminder_function` (optional) | `{module, atom}` literal tuple (REQ-754 criterion 2); the module's own reminder entry point, called as `function(prefix, now)` |
  | `:reference_targets` (optional) | `[String.t()]` literal list of managed type names (REQ-636); rule 19 of `Catalog.validate/2` |
  | `:ledger` (optional) | `%{String.t() => map()}` literal map of ledger registrations (REQ-684); rule 18 of `Catalog.validate/2` |
  | `:dictionary_fields` (optional) | `[%{entity_type: String.t(), field: String.t(), dictionary: String.t()}]` literal list (T-4788); rule 21 of `Catalog.validate/2` |
  | `:menu` (optional) | `[t:menu_record/0]` literal list of side-menu records (T-4630); rule 20 of `Catalog.validate/2` |

  If any `role_grants` value atom is absent from `permissions`, a
  `CompileError` is raised at the call site during compilation. Non-literal
  values are silently passed through to `manifest/0` (no compile-time check
  is possible for them; use `Catalog.validate/1` at test time).

  Modules that cannot use compile-time literals for all fields must continue
  to implement `def manifest/0` directly — `defmanifest` is additive and
  does not replace the `@callback` contract.
  """
  defmacro defmanifest(fields) do
    caller = __CALLER__

    # Evaluate all compile-time literal values from the keyword list AST to
    # obtain actual Elixir values for the permissions check.  This works
    # because defmanifest requires literal values at the call site.
    {kw, _bindings} = Code.eval_quoted(fields, [], caller)

    # T-4685 (D-286): a module whose permissions live in `priv/modules/<id>/access.json` has them
    # checked against that file as well as against its own `permissions` list.
    access_path =
      Path.expand("../../../priv/modules/#{Keyword.get(kw, :id)}/access.json", __DIR__)

    declared =
      with true <- File.regular?(access_path),
           {:ok, access} <- Letflow.Modules.AccessFile.parse(File.read!(access_path)) do
        for p <- access.permissions, do: p.name
      else
        _no_file_or_invalid -> []
      end

    permissions = Enum.map(Keyword.get(kw, :permissions, []), &Atom.to_string/1) ++ declared
    role_grants = Keyword.get(kw, :role_grants, %{})

    for {_role, perms} <- role_grants, perm <- perms do
      unless Atom.to_string(perm) in permissions do
        raise CompileError,
          file: caller.file,
          line: caller.line,
          description:
            "role_grants atom :#{perm} is not declared in permissions for module #{inspect(caller.module)}"
      end
    end

    manifest_map = Map.new(kw)

    quote do
      @external_resource unquote(access_path)
      def manifest(), do: unquote(Macro.escape(manifest_map))
    end
  end
end
