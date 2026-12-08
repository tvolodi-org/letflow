defmodule Letflow.PlatformFunctions.TenantFamily do
  @moduledoc """
  The platform family's catalogue entries: the tenant registration chain of the
  "Register a tenant" pilot (T-2588, gap G2; decision record
  `docs/migration/decisions/0094-platform-call-authority.md`).

  These are DECLARATIONS. The bodies of the functions and the dispatcher that
  runs them belong to the step library (gap G1); what this module states is what
  the AUTHORITY rule needs: the function name, the typed inputs and their
  source classes, the outputs, the permission the activator and the starter
  must hold, the side effects, the idempotency key and the fact that the whole
  family runs only in the platform tenant (INV-10).

  Every entry of the family requires `:TenantsManage`, the platform atom the
  tenant lifecycle routes already use (`Letflow.Api.Authorization` maps
  `POST /tenants` and the onboarding routes to it), so a holder of that atom is
  the one who may switch a version that calls the family on.

  ## The chain

      tenant.validate -> tenant.create -> tenant.provision ->
      tenant.record_lifecycle -> tenant.record_onboarding ->
      tenant.provision_realm_and_invite -> tenant.bind_realm -> tenant.grant_first_admins ->
      tenant.install_default_modules -> tenant.notify_admin

  `tenant.create` and the steps after it read the tenant id from the OUTPUT of
  an earlier platform step (source class `:step`), never from a human task's
  completer: a write-like input may never be `:person` (the T-2430 rule
  carried over by source class).
  """

  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.Entry.Input
  alias Letflow.PlatformFunctions.Entry.Output
  alias Letflow.PlatformFunctions.Entry.SideEffect

  @permission :TenantsManage
  @version "1"

  @doc """
  The entries this family declares, in chain order.
  """
  @spec entries() :: [Entry.t()]
  def entries do
    [
      validate(),
      derive_hostname(),
      create(),
      provision(),
      provision_realm_and_invite(),
      record_lifecycle(),
      record_onboarding(),
      bind_realm(),
      grant_first_admins(),
      install_default_modules(),
      notify_admin(),
      suspend(),
      reactivate(),
      purge(),
      set_script_policy()
    ]
  end

  @doc """
  The permission atom every entry of the family requires.
  """
  @spec permission() :: atom()
  def permission, do: @permission

  defp validate do
    %Entry{
      name: "tenant.validate",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "slug", type: :string, required: true, source_class: :start},
        %Input{name: "name", type: :string, required: true, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "reads the tenant registry and answers whether the slug is free",
          class: :read
        }
      ],
      idempotency_key: ["slug"],
      platform_tenant_only: true
    }
  end

  # D-270 (BP-PLATFORM-43): v6 of `platform.register_tenant` gives an empty hostname the short name,
  # a dot and the first allowed suffix. A step of its own, so v2..v5 keep their graphs byte for byte.
  defp derive_hostname do
    %Entry{
      name: "tenant.derive_hostname",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "slug", type: :string, required: true, source_class: :start},
        %Input{name: "hostname", type: :string, required: false, source_class: :start}
      ],
      outputs: [
        %Output{name: "hostname", type: :string},
        %Output{name: "hostname_derived", type: :boolean}
      ],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "reads the allowed hostname suffixes and answers the effective hostname",
          class: :read
        }
      ],
      idempotency_key: ["slug"],
      platform_tenant_only: true
    }
  end

  defp create do
    %Entry{
      name: "tenant.create",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "slug", type: :string, required: true, source_class: :start},
        %Input{name: "name", type: :string, required: true, source_class: :start},
        # v2 (T-2727): the caller's pre-allocated id becomes `tenants.id`; `tenant_type` is the
        # operator form's value (REQ-469). Both optional: v1's nodes still match this entry.
        %Input{name: "requested_tenant_id", type: :uuid, required: false, source_class: :start},
        %Input{name: "tenant_type", type: :string, required: false, source_class: :start}
      ],
      outputs: [%Output{name: "tenant_id", type: :uuid}],
      permission: @permission,
      side_effects: [
        %SideEffect{text: "writes the tenant registry row", class: :write_tenant_registry}
      ],
      idempotency_key: ["slug"],
      platform_tenant_only: true
    }
  end

  defp provision do
    %Entry{
      name: "tenant.provision",
      family: :platform,
      version: @version,
      inputs: [%Input{name: "tenant_id", type: :uuid, required: true, source_class: :step}],
      outputs: [%Output{name: "schema_name", type: :string}],
      permission: @permission,
      side_effects: [
        %SideEffect{text: "creates the tenant schema and runs its migrations", class: :ddl}
      ],
      idempotency_key: ["tenant_id"],
      platform_tenant_only: true
    }
  end

  # T-3153 (owner item 11, slice G1): the provisioner makes the realm and the first administrator,
  # and the administrator is invited by one mail. `tenant_id` is the provisioner's own idempotency
  # key (stable across retries). The temporary password is in no input and no output: the only
  # output is the realm id, which `tenant.bind_realm` binds as the next step.
  defp provision_realm_and_invite do
    %Entry{
      name: "tenant.provision_realm_and_invite",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "tenant_id", type: :uuid, required: true, source_class: :step},
        %Input{name: "admin_email", type: :string, required: true, source_class: :start},
        %Input{name: "name", type: :string, required: true, source_class: :start},
        %Input{name: "slug", type: :string, required: true, source_class: :start},
        %Input{name: "language", type: :string, required: false, source_class: :start},
        # T-3154: the tenant's host; its first label is what the realm registers as callback and web
        # origin (the visitor's chosen host label differs from the `t-<hex>` slug).
        %Input{name: "hostname", type: :string, required: false, source_class: :start}
      ],
      outputs: [%Output{name: "realm_id", type: :string}],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text:
            "asks the tenant provisioner for the realm and the first administrator, and mails the invitation once",
          class: :outbound
        }
      ],
      idempotency_key: ["tenant_id"],
      platform_tenant_only: true
    }
  end

  defp record_lifecycle do
    %Entry{
      name: "tenant.record_lifecycle",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "tenant_id", type: :uuid, required: true, source_class: :step},
        %Input{name: "requested_tenant_id", type: :uuid, required: false, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "writes the tenant's lifecycle row from its admission",
          class: :write_tenant_registry
        }
      ],
      idempotency_key: ["tenant_id"],
      platform_tenant_only: true
    }
  end

  defp record_onboarding do
    %Entry{
      name: "tenant.record_onboarding",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "tenant_id", type: :uuid, required: true, source_class: :step},
        %Input{name: "hostname", type: :string, required: false, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "writes the tenant's onboarding record (its hostname)",
          class: :write_tenant_registry
        }
      ],
      idempotency_key: ["tenant_id"],
      platform_tenant_only: true
    }
  end

  defp bind_realm do
    %Entry{
      name: "tenant.bind_realm",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "tenant_id", type: :uuid, required: true, source_class: :step},
        %Input{name: "realm_id", type: :string, required: false, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{text: "calls the identity provider's realm API", class: :outbound}
      ],
      idempotency_key: ["tenant_id"],
      platform_tenant_only: true
    }
  end

  defp grant_first_admins do
    %Entry{
      name: "tenant.grant_first_admins",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "tenant_id", type: :uuid, required: true, source_class: :step},
        %Input{name: "admin_email", type: :string, required: false, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "grants the first administrator of the new tenant",
          class: :write_tenant_registry
        }
      ],
      idempotency_key: ["tenant_id"],
      platform_tenant_only: true
    }
  end

  defp install_default_modules do
    %Entry{
      name: "tenant.install_default_modules",
      family: :platform,
      version: @version,
      inputs: [%Input{name: "tenant_id", type: :uuid, required: true, source_class: :step}],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "installs the new tenant's default modules",
          class: :write_tenant_registry
        }
      ],
      idempotency_key: ["tenant_id"],
      platform_tenant_only: true
    }
  end

  # T-2727 (V8): the notification of the registration, as a platform step. The body sends v1's
  # `tenant_registered` declaration through `Letflow.NotificationSteps.Dispatcher` (the G14
  # allow-list at dispatch, the send cap, one delivery row with no address). The key is the tenant:
  # one registration notice per tenant.
  defp notify_admin do
    %Entry{
      name: "tenant.notify_admin",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "tenant_id", type: :uuid, required: true, source_class: :step},
        %Input{name: "admin_email", type: :string, required: true, source_class: :start},
        %Input{name: "name", type: :string, required: true, source_class: :start},
        %Input{name: "slug", type: :string, required: true, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "sends the registration notice to the new tenant's first administrator",
          class: :outbound
        }
      ],
      idempotency_key: ["tenant_id"],
      platform_tenant_only: true
    }
  end

  # T-2972 (BP-PLATFORM-02 G1): the tenant lifecycle entries. The tenant is named by its slug (a start
  # variable, as `tenant.create` does). A lifecycle change is a REQUEST, not a state (suspend, reactivate,
  # suspend again are three real changes of one tenant), so the key is the slug AND a `request_id` the
  # starter makes fresh for each start: a retry of the same step is the same call, a new start is a new one.
  defp suspend do
    %Entry{
      name: "tenant.suspend",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "slug", type: :string, required: true, source_class: :start},
        %Input{name: "request_id", type: :string, required: true, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text: "deactivates the tenant and releases its runtime",
          class: :write_tenant_registry
        }
      ],
      idempotency_key: ["slug", "request_id"],
      platform_tenant_only: true
    }
  end

  defp reactivate do
    %Entry{
      name: "tenant.reactivate",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "slug", type: :string, required: true, source_class: :start},
        %Input{name: "request_id", type: :string, required: true, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{text: "activates a deactivated tenant again", class: :write_tenant_registry}
      ],
      idempotency_key: ["slug", "request_id"],
      platform_tenant_only: true
    }
  end

  # DESTRUCTIVE. Refused unless `confirm` equals the slug, the tenant is suspended and is not a
  # production tenant (`Letflow.PlatformFunctions.Impl.TenantPurge`).
  defp purge do
    %Entry{
      name: "tenant.purge",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "slug", type: :string, required: true, source_class: :start},
        %Input{name: "confirm", type: :string, required: true, source_class: :start},
        %Input{name: "request_id", type: :string, required: true, source_class: :start}
      ],
      outputs: [],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text:
            "DESTRUCTIVE: drops the suspended tenant's schema and deletes its data (never a production tenant)",
          class: :ddl
        }
      ],
      idempotency_key: ["slug", "request_id"],
      platform_tenant_only: true
    }
  end

  # BP-PLATFORM-04 G1 (T-3020): a tenant's script policy (kill switch, solo-audited flag) as a
  # platform step. The starter names the tenant (`:start`, like `tenant.create`'s slug); the body
  # resolves it against the registry and refuses an unknown id and the platform tenant itself. The
  # key is the instance, the target and the value: a retry of the same step is the same call, and a
  # set of the value the tenant already has writes nothing (the Policy no-op rule).
  # Side effect class: the closed list has no policy class, and the write is a tenant-registry
  # write (the policy row of a registered tenant), so it uses `:write_tenant_registry`.
  defp set_script_policy do
    %Entry{
      name: "tenant.set_script_policy",
      family: :platform,
      version: @version,
      inputs: [
        %Input{name: "tenant_id", type: :uuid, required: true, source_class: :start},
        %Input{name: "setting", type: :string, required: true, source_class: :start},
        %Input{name: "value", type: :boolean, required: true, source_class: :start},
        %Input{name: "reason", type: :string, required: true, source_class: :start}
      ],
      outputs: [
        %Output{name: "kill_switch_on", type: :string},
        %Output{name: "solo_audited_allowed", type: :string}
      ],
      permission: @permission,
      side_effects: [
        %SideEffect{
          text:
            "sets the tenant's script kill switch or its solo-audited allowance, and audits it",
          class: :write_tenant_registry
        }
      ],
      # T-3504: a policy is switched on, off and on again, so each start is its own call.
      idempotency_key: [Entry.instance_scope(), "tenant_id", "setting", "value"],
      platform_tenant_only: true
    }
  end
end
