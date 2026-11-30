defmodule Letflow.Notifications do
  @moduledoc """
  Notification delivery (REQ-584, GH #3310), part 1 (part 2 adds `list_deliveries/2`, read by
  `GET /notification-deliveries`): the `task_assigned` mail sent after
  `Letflow.Tasks.assign_task/3` / `reassign_task/3` commit, and the per-tenant
  `notification_deliveries` log (one send attempt, one row).

  `after_assignment/3` is the only entry point of the assignment path. It never raises and
  returns `:ok`, so the assignment result is never changed (INV-8). It starts ONE delivery on
  `Letflow.Notifications.TaskSupervisor`; a refused start (`max_children`) writes no row, a
  documented best-effort limit. The delivery renders the stored template of the tenant's
  `default_locale` (fallback `"en"`) through `Letflow.NotificationTemplates.preview/6` and calls
  the configured `Letflow.LoginDiscovery.Notifier` adapter's `deliver_message/1` inside an
  isolated, time-limited task (`Dispatch.timeout_ms/0`).

  Outcome rows: `sent` (no reason); `skipped` / `no_email` (no user row or an empty address, no
  adapter call); `skipped` / `adapter_noop` (the Noop adapter is configured, not called);
  `skipped` / `rate_limited` (the tenant's outbound send cap refused the send; nothing left the
  platform); `failed` / `adapter_error` (an adapter error, raise, exit or timeout, or a template that does
  not render, e.g. an invalid `default_locale`, with no adapter call). A subject over 200
  codepoints after rendering is refused by the Smtp adapter (`:invalid_message`) and so logs
  `failed` / `adapter_error`; it is not truncated.

  The log holds no subject, body, recipient address or error text, and this module never
  logs or inspects them: only fixed log lines (INV-4). Tenant data is reached with the
  tenant's `:prefix` only (INV-1).

  ## The notification step (T-2592, pilot gap G4)

  `deliver_to_address/6` is the send path of a NOTIFICATION STEP: it reaches an
  address the step resolved from a variable of the running instance, not a user
  of the tenant. The tenant of the row it writes is DERIVED from the schema the
  row is written into (decision 0003's addendum), and the send is bound by the
  tenant's OUTBOUND SEND CAP -- per tenant and per channel, per hour and per
  day. The row it writes holds no address, no subject and no body, exactly like
  every other row of this log (INV-4).

  The cap is RESERVED before the send, not counted after it
  (`Letflow.Notifications.OutboundCap`): the slot is taken out of the tenant's
  counter (committed on its own when the caller holds no transaction, see
  `OutboundCap`), so a send is accounted for whether or not the
  outcome row of this log can be written afterwards. Counting the log instead
  made an unwritable log row an uncounted send -- a send that had already left
  the platform and never tripped the ceiling.

  ## Restore mode (T-3440)
  `deliver/7` sends nothing and writes no row while the tenant's outbound sends are held
  (`Letflow.Release.hold_outbound/1`). A user mail has no durable queue, so one that falls due
  during a hold is not sent later; a producer that reads this log to see whether it already sent
  (the asset reminder) tries again on its next run. The bell entry is not affected.

  ## E-mail copy of the bell (T-1571)
  The assignment mail is the e-mail copy of the bell entry and is gated: the tenant setting
  `notifications.email_copy` must be `true` (absent = off, no log row); the user must not have
  set the preference `notifications.email` to `"off"`; and at most 20 assignment mails per
  recipient per rolling hour are sent (counted from the tenant's own log rows). Skips write no
  row (`notification_deliveries.reason` is a column CHECK; a new reason would need a tenant
  migration). An adapter failure is retried inside the delivery task (`retries: 2`, backoff from
  `config :letflow, Letflow.Notifications, retry_backoff_ms`, default 1 s / 5 s); still ONE log
  row, written after the last attempt. The other callers of `deliver/6` (other modules) do not
  retry. There is no durable queue: a node restart loses an in-flight delivery.
  """

  import Ecto.Query, only: [from: 2]
  require Logger

  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.User
  alias Letflow.LoginDiscovery.Dispatch
  alias Letflow.LoginDiscovery.Notifier.Noop
  alias Letflow.NotificationTemplates
  alias Letflow.Notifications.Address
  alias Letflow.Notifications.Delivery
  alias Letflow.Notifications.File, as: NotificationFile
  alias Letflow.Notifications.Files
  alias Letflow.Notifications.OutboundCap
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @supervisor Letflow.Notifications.TaskSupervisor
  @default_locale "en"
  @max_value_chars 500
  @email_copy_per_hour 20
  @default_backoff_ms [1_000, 5_000]

  @doc """
  Starts the `task_assigned` delivery for a committed (re)assignment. Never raises; returns `:ok`.
  """
  @spec after_assignment(EngineTask.t(), String.t(), String.t()) :: :ok
  def after_assignment(%EngineTask{} = task, user_id, prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, _pid} <-
           Task.Supervisor.start_child(@supervisor, fn ->
             deliver_assignment_copy(task, user_id, prefix, tenant_id)
           end) do
      :ok
    else
      _other ->
        Logger.warning("notifications: delivery not started")
        :ok
    end
  rescue
    _exception ->
      Logger.warning("notifications: delivery not started")
      :ok
  catch
    _kind, _reason ->
      Logger.warning("notifications: delivery not started")
      :ok
  end

  def after_assignment(_task, _user_id, _prefix), do: :ok

  @doc """
  Starts ONE delivery of any registered template on the delivery supervisor; the generic form
  of `after_assignment/3`. `values_fun` is `(User.t(), prefix, Tenant.t() | nil -> %{String.t() =>
  String.t()})`; it runs inside the delivery task, so any lookup it makes is off the caller's
  path, and a raise there logs `failed` / `adapter_error`. `trigger_ref` must be a UUID. Never
  raises; returns `:ok` (a refused start writes no row).
  """
  @spec start_delivery(String.t(), term(), term(), function(), String.t()) :: :ok
  def start_delivery(template_key, user_id, trigger_ref, values_fun, prefix)
      when is_binary(template_key) and is_function(values_fun, 3) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, _pid} <-
           Task.Supervisor.start_child(@supervisor, fn ->
             deliver(template_key, user_id, trigger_ref, values_fun, prefix, tenant_id)
           end) do
      :ok
    else
      _other ->
        Logger.warning("notifications: delivery not started")
        :ok
    end
  rescue
    _exception ->
      Logger.warning("notifications: delivery not started")
      :ok
  catch
    _kind, _reason ->
      Logger.warning("notifications: delivery not started")
      :ok
  end

  def start_delivery(_template_key, _user_id, _trigger_ref, _values_fun, _prefix), do: :ok

  @doc false
  @spec deliver_assignment_copy(EngineTask.t(), term(), String.t(), String.t()) :: :ok
  def deliver_assignment_copy(task, user_id, prefix, tenant_id) do
    cond do
      not email_copy_enabled?(tenant_id) ->
        :ok

      Letflow.UserPreferences.email_opt_out?(prefix, user_id) ->
        Logger.info("notifications: email copy skipped (opt-out)")
        :ok

      rate_limited?(prefix, user_id) ->
        Logger.info("notifications: email copy skipped (rate limit)")
        :ok

      true ->
        deliver_task_assigned(task, user_id, prefix, tenant_id, retries: 2)
    end
  rescue
    _exception ->
      Logger.warning("notifications: email copy check failed")
      :ok
  catch
    _kind, _reason ->
      Logger.warning("notifications: email copy check failed")
      :ok
  end

  @doc "Whether a bell e-mail copy is enabled for this tenant and recipient; fails closed."
  @spec email_copy_allowed?(String.t(), String.t(), String.t()) :: boolean()
  def email_copy_allowed?(prefix, tenant_id, user_id) do
    email_copy_enabled?(tenant_id) and not Letflow.UserPreferences.email_opt_out?(prefix, user_id)
  rescue
    _ -> false
  catch
    _, _ -> false
  end

  # Only a stored `true` enables; a missing tenant, nil settings or any other value is off.
  defp email_copy_enabled?(tenant_id) do
    case Repo.get(Tenant, tenant_id) do
      %Tenant{settings: %{"notifications.email_copy" => true}} -> true
      _other -> false
    end
  end

  # Fail closed: a count that cannot be read counts as limited (rescued by the caller).
  defp rate_limited?(prefix, user_id) do
    case Ecto.UUID.cast(user_id) do
      {:ok, id} ->
        since = DateTime.add(DateTime.utc_now(), -3600, :second)

        count =
          Repo.aggregate(
            from(d in Delivery,
              where:
                d.recipient_user_id == ^id and d.template_key == "task_assigned" and
                  d.inserted_at > ^since
            ),
            :count,
            prefix: prefix
          )

        count >= @email_copy_per_hour

      :error ->
        true
    end
  end

  @doc """
  Renders, sends and logs one `task_assigned` mail; writes exactly one log row. Runs inside the
  delivery task; public for tests. Never raises.
  """
  @spec deliver_task_assigned(EngineTask.t(), term(), String.t(), String.t()) :: :ok
  def deliver_task_assigned(task, user_id, prefix, tenant_id, opts \\ []) do
    deliver(
      "task_assigned",
      user_id,
      task.id,
      fn user, prefix, tenant -> values(task, user, prefix, tenant) end,
      prefix,
      tenant_id,
      opts
    )
  end

  @doc false
  @spec deliver(String.t(), term(), term(), function(), String.t(), String.t(), keyword()) :: :ok
  def deliver(template_key, user_id, trigger_ref, values_fun, prefix, tenant_id, opts \\ []) do
    if TenantProvisioning.outbound_held?(prefix) do
      # T-3440, restore mode: nothing is sent and no row is written.
      Logger.info("notifications: delivery held")
    else
      send_to_user(template_key, user_id, trigger_ref, values_fun, prefix, tenant_id, opts)
    end

    :ok
  rescue
    _exception -> warn_write_failed()
  catch
    _kind, _reason -> warn_write_failed()
  end

  defp send_to_user(template_key, user_id, trigger_ref, values_fun, prefix, tenant_id, opts) do
    retries = Keyword.get(opts, :retries, 0)
    tenant = safe(fn -> Repo.get(Tenant, tenant_id) end)
    locale = locale_of(tenant)

    {status, reason} = outcome(template_key, values_fun, user_id, prefix, tenant, locale, retries)

    log(
      %{
        tenant_id: tenant_id,
        template_key: template_key,
        locale: locale_string(locale),
        recipient_user_id: cast_uuid(user_id),
        status: status,
        reason: reason,
        trigger_ref: trigger_ref
      },
      prefix
    )
  end

  @doc """
  Sends ONE registered template to an ADDRESS -- the notification step of the
  "Register a tenant" pilot (T-2592, gap G4).

  The other send path (`deliver/7`) reaches a USER of the tenant and reads the
  address from the user's own row. This one reaches an address the CALLER
  resolved from a variable of the running instance, so it checks the address
  itself (`Letflow.Notifications.Address`) and it is bound by the tenant's
  OUTBOUND SEND CAP.

  ## The tenant of the row is DERIVED

  A row physically sits in ONE tenant's schema, so the tenant it claims to
  belong to is DERIVED from that schema and never accepted as an
  independently-trusted field from the caller (decision 0003's addendum: the
  value written into a table's `tenant_id` column is derived by the writing
  context module from the Postgres schema it is already writing into). The
  caller passes the `:prefix` only; a prefix that names no tenant is a refusal
  and NOTHING is sent.

  ## The cap

  The cap is RESERVED before the send (`Letflow.Notifications.OutboundCap`), not
  counted after it: the tenant's own counter row is incremented (committed on
  its own when the caller holds no transaction), so a send is accounted for whether or not this log's outcome row
  can be written afterwards. Counting the log instead made an unwritable log row
  an UNCOUNTED send -- a send that had already left the platform and never
  tripped the ceiling (the flooding the cap exists to stop).

  The counter holds no address (INV-4), so the cap is counted per tenant and per
  CHANNEL, never per address and never per template. An ADDRESS send is the
  outbound channel of the notification step; the tenant's own bell copy (a user
  id) has its own per-recipient limit and is not part of this cap. The TEMPLATE
  KEY does not multiply the cap -- every address send of the tenant counts,
  whatever template it carried (the decided rule of the G2 authority record,
  option A (c) item 7: a cap per tenant and channel, per hour and per day). A
  send the cap refused costs nothing and must not keep the tenant blocked: the
  reservation is taken only once the address has been accepted, so a refused
  address takes no slot. The caps are SETTINGS
  (`notifications.outbound_cap_per_hour`, `notifications.outbound_cap_per_day`),
  not rules: an absent or malformed setting falls back to the platform default.

  Over the cap the row records `skipped` / `rate_limited` and NOTHING is sent.
  A cap that cannot be reserved at all (the database is unreachable) is treated
  as a cap that is over: nothing is sent.

  The row it writes holds no address, no subject and no body (INV-4): the
  recipient of an address send is not a user, so `recipient_user_id` is empty.

  Never raises. Returns the outcome of the attempt as `{status, reason}` -- the
  same vocabulary the row carries -- so the caller (the notification step) can
  record it as the step's result. A prefix that names no tenant is
  `{:error, :invalid_schema_name}`: nothing was sent and no row was written.
  """
  @spec deliver_to_address(String.t(), term(), term(), map(), String.t(), keyword()) ::
          {String.t(), String.t() | nil} | {:error, atom()}
  def deliver_to_address(template_key, address, trigger_ref, values, prefix, opts \\ [])
      when is_binary(template_key) and is_map(values) and is_binary(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      retries = Keyword.get(opts, :retries, 0)
      tenant = safe(fn -> Repo.get(Tenant, tenant_id) end)
      locale = locale_of(tenant)
      {hour_cap, day_cap} = outbound_caps(tenant)

      {status, reason} =
        address_outcome(template_key, address, values, %{
          prefix: prefix,
          tenant_id: tenant_id,
          locale: locale,
          retries: retries,
          hour_cap: hour_cap,
          day_cap: day_cap
        })

      log(
        %{
          tenant_id: tenant_id,
          template_key: template_key,
          locale: locale_string(locale),
          recipient_user_id: nil,
          status: status,
          reason: reason,
          trigger_ref: trigger_ref
        },
        prefix
      )

      {status, reason}
    else
      {:error, _code} -> {:error, :invalid_schema_name}
    end
  rescue
    _exception ->
      warn_write_failed()
      {"failed", "adapter_error"}
  catch
    _kind, _reason ->
      warn_write_failed()
      {"failed", "adapter_error"}
  end

  @doc """
  The FILE CHANNEL of the notification step (T-2596, pilot gap G12): renders
  the registered template and writes it into the tenant's own file area
  (`Letflow.Notifications.Files`).

  The mail channel leaves the platform; the file channel does not -- the bytes
  stay in the tenant's own schema, so there is no address and no file-system
  path (the pilot's spike, section 2.h). The rules that do not depend on the
  channel are the same ones: the tenant comes from the `:prefix` (INV-1 (c)),
  the send cap is RESERVED before anything is written, and the outcome uses
  the same vocabulary, so the engine records one kind of step result.

  The name of the file is generated by the SERVER; `declared_name` is only the
  stem of it. It was refused at activation if it was path-like
  (`Letflow.Definitions.NotifyCalls`), and it is sanitised again here, so a
  name cannot become a path on either road.

  Never raises. Returns the outcome as `{status, reason}` or
  `{:error, :invalid_schema_name}` (a prefix that names no tenant: nothing was
  written).
  """
  @spec deliver_to_file(String.t(), map(), term(), String.t(), keyword()) ::
          {String.t(), String.t() | nil} | {:error, atom()}
  def deliver_to_file(template_key, values, trigger_ref, prefix, opts \\ [])
      when is_binary(template_key) and is_map(values) and is_binary(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      tenant = safe(fn -> Repo.get(Tenant, tenant_id) end)
      locale = locale_of(tenant)
      {hour_cap, day_cap} = outbound_caps(tenant)

      file_outcome(template_key, values, %{
        prefix: prefix,
        tenant_id: tenant_id,
        locale: locale,
        hour_cap: hour_cap,
        day_cap: day_cap,
        trigger_ref: trigger_ref,
        declared_name: Keyword.get(opts, :declared_name)
      })
    else
      {:error, _code} -> {:error, :invalid_schema_name}
    end
  rescue
    _exception -> {"failed", "adapter_error"}
  catch
    _kind, _reason -> {"failed", "adapter_error"}
  end

  # The file outcome. The cap is reserved FIRST (the file channel is a channel
  # of the tenant's cap, counted on its own rows), then the template is
  # rendered and the bytes are written into the area.
  defp file_outcome(template_key, values, ctx) do
    case OutboundCap.reserve(ctx.prefix, "file", ctx.hour_cap, ctx.day_cap) do
      :reserved ->
        with {:ok, %{subject: subject, body: body}} <-
               NotificationTemplates.preview(
                 ctx.prefix,
                 template_key,
                 ctx.locale,
                 nil,
                 nil,
                 values
               ) do
          write_file(template_key, subject, body, ctx)
        else
          _error -> {"failed", "adapter_error"}
        end

      {:error, :rate_limited} ->
        # Over the cap: NOTHING is written and the step says so.
        {"skipped", "rate_limited"}

      {:error, _cap_unavailable} ->
        # The cap could not be read: nothing is written, and the step does not
        # call it a rate limit -- it is a failed (retryable) step.
        {"failed", "adapter_error"}
    end
  end

  # The bytes of the file: the subject of the template, a blank line and the
  # body. The size is bounded by the area itself (`Letflow.Notifications.Files`
  # refuses a file over its cap).
  defp write_file(template_key, subject, body, ctx) do
    bytes = subject <> "\n\n" <> body <> "\n"

    case Files.write(ctx.prefix, %{
           template_key: template_key,
           content_type: Files.content_type(),
           bytes: bytes,
           trigger_ref: ctx.trigger_ref,
           declared_name: ctx.declared_name
         }) do
      {:ok, _row} -> {"sent", nil}
      {:error, :file_too_large} -> {"failed", "adapter_error"}
      {:error, _other} -> {"failed", "adapter_error"}
    end
  end

  defp address_outcome(template_key, address, values, ctx) do
    if Address.valid?(address) do
      case OutboundCap.reserve(ctx.prefix, ctx.hour_cap, ctx.day_cap) do
        :reserved ->
          with {:ok, %{subject: subject, body: body}} <-
                 NotificationTemplates.preview(
                   ctx.prefix,
                   template_key,
                   ctx.locale,
                   nil,
                   nil,
                   values
                 ) do
            send_message(%{to: address, subject: subject, body: body}, ctx.retries)
          else
            _error -> {"failed", "adapter_error"}
          end

        {:error, :rate_limited} ->
          # Over the cap: the row says so and NOTHING leaves the platform. The
          # reservation is taken BEFORE the send, so a send that cannot be
          # accounted for never happens.
          {"skipped", "rate_limited"}

        {:error, _cap_unavailable} ->
          # The cap could not be read: nothing is sent, and the row must not
          # call that a rate limit. A failed (retryable) step it is.
          {"failed", "adapter_error"}
      end
    else
      # No address, or one a mail server would refuse: nothing is sent, and no
      # slot of the cap is taken (the attempt never reached the adapter).
      {"skipped", "no_email"}
    end
  end

  # The caps are SETTINGS, not rules: an absent or malformed setting falls back
  # to the platform default. A tenant cannot raise the cap above the default by
  # writing a setting -- only lower it. The ceiling and the reading live with
  # the settings that may not pass it (`Letflow.Identity.Tenant`), so the write
  # side and this side share one number.
  defp outbound_caps(tenant) do
    settings =
      case tenant do
        %Tenant{settings: settings} when is_map(settings) -> settings
        _other -> %{}
      end

    Tenant.outbound_caps(settings)
  end

  defp outcome(template_key, values_fun, user_id, prefix, tenant, locale, retries) do
    case recipient(user_id, prefix) do
      {:ok, user} ->
        render_and_send(template_key, values_fun, user, prefix, tenant, locale, retries)

      :none ->
        {"skipped", "no_email"}
    end
  end

  defp recipient(user_id, prefix) do
    with {:ok, id} <- Ecto.UUID.cast(user_id),
         %User{email: email} = user when is_binary(email) and email != "" <-
           safe(fn -> Repo.get(User, id, prefix: prefix) end) do
      {:ok, user}
    else
      _other -> :none
    end
  end

  defp render_and_send(template_key, values_fun, user, prefix, tenant, locale, retries) do
    with values when is_map(values) <- safe(fn -> values_fun.(user, prefix, tenant) end),
         {:ok, %{subject: subject, body: body}} <-
           NotificationTemplates.preview(prefix, template_key, locale, nil, nil, values) do
      send_message(%{to: user.email, subject: subject, body: body}, retries)
    else
      _error -> {"failed", "adapter_error"}
    end
  end

  defp send_message(message, retries) do
    adapter = Dispatch.adapter()

    if adapter == Noop do
      {"skipped", "adapter_noop"}
    else
      case run_with_retries(adapter, message, retries, backoffs()) do
        :ok -> {"sent", nil}
        _failure -> {"failed", "adapter_error"}
      end
    end
  end

  defp run_with_retries(adapter, message, retries, backoffs) do
    case run_adapter(adapter, message) do
      :ok ->
        :ok

      _failure when retries > 0 ->
        {wait, rest} =
          case backoffs do
            [w | r] -> {w, r}
            [] -> {0, []}
          end

        if wait > 0, do: Process.sleep(wait)
        run_with_retries(adapter, message, retries - 1, rest)

      failure ->
        failure
    end
  end

  defp backoffs do
    :letflow
    |> Application.get_env(__MODULE__, [])
    |> Keyword.get(:retry_backoff_ms, @default_backoff_ms)
  end

  defp run_adapter(adapter, message) do
    task =
      Task.Supervisor.async_nolink(@supervisor, fn ->
        try do
          adapter.deliver_message(message)
        rescue
          _exception -> {:error, :failed}
        catch
          _kind, _reason -> {:error, :failed}
        end
      end)

    case Task.yield(task, Dispatch.timeout_ms()) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      _timeout_or_exit -> {:error, :failed}
    end
  rescue
    _exception -> {:error, :failed}
  catch
    _kind, _reason -> {:error, :failed}
  end

  defp values(task, user, prefix, tenant) do
    %{
      "task_name" => text(task.node_name),
      "process_name" => text(process_name(task, prefix)),
      "assignee_name" =>
        text(if(user.display_name in [nil, ""], do: user.username, else: user.display_name)),
      "due_date" => "",
      "tenant_name" => text(tenant && tenant.display_name)
    }
  end

  defp process_name(task, prefix) do
    safe(fn ->
      Repo.one(
        from(s in InstanceDefinitionSnapshot,
          where: s.instance_id == ^task.instance_id,
          select: s.definition_name
        ),
        prefix: prefix
      )
    end)
  end

  @doc false
  @spec text(term()) :: String.t()
  def text(value) when is_binary(value), do: String.slice(value, 0, @max_value_chars)
  def text(_other), do: ""

  @doc false
  def locale_of(%Tenant{settings: %{"default_locale" => locale}}) when not is_nil(locale),
    do: locale

  def locale_of(_tenant), do: @default_locale

  # The row's locale column is text NOT NULL: a non-binary stored value (raw write only) is
  # logged as the default locale name after the template render refused it.
  defp locale_string(locale) when is_binary(locale), do: locale
  defp locale_string(_other), do: @default_locale

  defp cast_uuid(value) do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} -> uuid
      :error -> nil
    end
  end

  defp safe(fun) do
    fun.()
  rescue
    _exception -> nil
  end

  @doc """
  The tenant's delivery log, newest first, at most 100 rows (REQ-584 part 2). `status` is nil (no
  filter) or one of `Delivery.statuses/0`; any other value is `{:error, :invalid_status}`. The
  tenant is the `:prefix` only (INV-1).
  """
  @spec list_deliveries(String.t(), term()) :: {:ok, [Delivery.t()]} | {:error, :invalid_status}
  def list_deliveries(prefix, status \\ nil)

  def list_deliveries(prefix, nil), do: {:ok, query_deliveries(from(d in Delivery, []), prefix)}

  def list_deliveries(prefix, status) when is_binary(status) do
    if status in Delivery.statuses() do
      {:ok, query_deliveries(from(d in Delivery, where: d.status == ^status), prefix)}
    else
      {:error, :invalid_status}
    end
  end

  def list_deliveries(_prefix, _status), do: {:error, :invalid_status}

  defp query_deliveries(query, prefix) do
    query
    |> Ecto.Query.order_by([d], desc: d.inserted_at, desc: d.id)
    |> Ecto.Query.limit(100)
    |> Repo.all(prefix: prefix)
  end

  @doc """
  Whether the step that sends this template for this trigger reference already
  did its work (pilot gap G7: "a retry of a step that already did its work
  changes nothing").

  The mail channel already SENT: a `notification_deliveries` row with the
  status `sent`. The file channel already wrote its file: a
  `notification_files` row for the same template and trigger. A delivery that
  FAILED is NOT "already done" -- that step may be sent again.

  The rows carry no address and no body (INV-4): the check is on the channel,
  the template key, the trigger reference and the status only. The trigger
  reference must be a UUID; a reference that is not one is answered `false`
  (no row can carry it). A schema that has neither table (a tenant
  provisioned before those migrations) answers `false` rather than raising
  (INV-8).
  """
  @spec already_delivered?(String.t(), String.t(), String.t(), keyword()) :: boolean()
  def already_delivered?(channel, template_key, trigger_ref, opts)
      when is_binary(channel) and is_binary(template_key) and is_binary(trigger_ref) and
             is_list(opts) do
    prefix = Keyword.get(opts, :prefix)

    case Ecto.UUID.cast(trigger_ref) do
      {:ok, uuid} -> delivered?(channel, template_key, uuid, prefix)
      :error -> false
    end
  rescue
    _exception -> false
  end

  defp delivered?("email", template_key, uuid, prefix) do
    query =
      from(d in Delivery,
        where: d.template_key == ^template_key and d.trigger_ref == ^uuid and d.status == "sent",
        limit: 1
      )

    Repo.exists?(query, prefix: prefix)
  rescue
    _exception -> false
  end

  defp delivered?("file", template_key, uuid, prefix) do
    query =
      from(f in NotificationFile,
        where: f.template_key == ^template_key and f.trigger_ref == ^uuid,
        limit: 1
      )

    Repo.exists?(query, prefix: prefix)
  rescue
    _exception -> false
  end

  defp delivered?(_other, _template_key, _uuid, _prefix), do: false

  # Total: the outcome row is a record of what happened, so a row that cannot
  # be written must not change what the caller is told (a mail that went out is
  # not a failed send).
  defp log(attrs, prefix) do
    case Repo.insert(Delivery.changeset(attrs), prefix: prefix) do
      {:ok, _row} -> :ok
      {:error, _changeset} -> warn_write_failed()
    end
  rescue
    _exception -> warn_write_failed()
  catch
    _kind, _reason -> warn_write_failed()
  end

  defp warn_write_failed do
    Logger.warning("notifications: delivery log write failed")
    :ok
  end
end
