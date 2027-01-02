defmodule Letflow.Modules.Exam.Notifications do
  @moduledoc """
  Exam notification mails (REQ-597, GH #3363), part A: the `exam_result` mail the candidate gets
  when a session is scored. It rides the REQ-584 delivery log through
  `Letflow.Notifications.start_delivery/5`; this module owns only the exam wording and the flag.

  Default off: `config :letflow, :exam_notifications_enabled` (read by `enabled?/0` only; the
  string `"true"` is off). `result/3` is called by `Letflow.Modules.Exam.Session` after the submit
  transaction committed. It never raises and returns `:ok` whatever happens (INV-8), and with
  the flag off it touches nothing: no task, no row, no adapter call. A replayed submit or a
  grading-pending outcome (`passed: nil`) sends nothing.

  The delivery log holds ids only (INV-4); the recipient is looked up by the tenant `:prefix`
  only (INV-1). Part B adds `assigned/2` (`exam_assigned`) and `send_reminders/2`
  (`exam_reminder`); `POST /assignments` calls `assigned/2`, and the platform's own hourly
  reminder sweep calls `send_reminders/2` through `sweep/2` (the manifest key
  `:reminder_function` of `Letflow.Modules.Exam`).

  The in-app bell row of an assignment (`Letflow.UserNotifications`, the kind `exam_assigned`) is
  written by `assigned/2` as well, and it does NOT stand behind the flag: the flag is the switch
  of the exam MAIL channel, the bell row is the notice of the platform itself, and the bell rows
  of the other kinds stand behind no flag either. The slice of `docs/status/item-audit-L-06.md`
  (S1) decides so and says why.

  The bell row of a RESULT (`Letflow.UserNotifications`, the kind `exam_result`) is written by
  `result/3` next to the mail of the same event, and it does NOT stand behind the flag either,
  for the same reason: the flag switches the exam MAIL channel, the bell row is the notice of
  the platform itself (S2 of the same audit decides so and says why). The row is written for the
  candidate of the scored session and for nobody else, and it carries the session id as its
  reference. A replayed submit writes no row (the session was already scored) and a
  grading-pending outcome (`passed: nil`) writes none either: there is no result to announce yet.

  The REMINDER (`exam_reminder`) has its caller since the slice S3 of the same audit: the exam
  module declares the platform's generic reminder hook in its own manifest (the key
  `:reminder_function`), and the platform's hourly sweep (`Letflow.Scheduler.ModuleReminderSweep`)
  calls `sweep/2` of this module as `function(prefix, now)` for every tenant the module is
  installed and active in. The sweep passes its own clock on, so the window of the reminder is
  the window of that pass, and the cadence of the platform holds: at most one pass per hour per
  tenant. The flag stays in front of it: with `exam_notifications_enabled` off the sweep writes
  nothing (the same default-off rule as the other exam sends).
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.User
  alias Letflow.Modules.TenantModule
  alias Letflow.Notifications
  alias Letflow.Notifications.Delivery
  alias Letflow.Repo
  alias Letflow.TenantProvisioning
  alias Letflow.UserNotifications

  @locales ["en", "ru", "kk"]

  @doc "True only when the flag is the boolean `true`."
  @spec enabled?() :: boolean()
  def enabled?, do: Application.get_env(:letflow, :exam_notifications_enabled, false) == true

  @doc """
  Starts the `exam_result` delivery for a freshly scored session. `ref` carries the session,
  user and exam ids taken from the locked session row.

  The in-app bell row of the same event (`Letflow.UserNotifications`, the kind `exam_result`) is
  written for the candidate whatever the flag says (the row is not a mail): see the moduledoc.
  """
  @spec result(String.t(), map(), map()) :: :ok
  def result(prefix, %{session_id: session_id, user_id: user_id, exam_id: exam_id}, outcome) do
    if sendable?(outcome) do
      bell_result(prefix, user_id, session_id, exam_id)

      if enabled?() do
        Notifications.start_delivery(
          "exam_result",
          user_id,
          session_id,
          fn user, prefix, tenant -> values(user, prefix, tenant, exam_id, outcome) end,
          prefix
        )
      end
    end

    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  def result(_prefix, _ref, _outcome), do: :ok

  defp sendable?(%{status: status, passed: passed}) when is_boolean(passed),
    do: status in [:submitted, :auto_submitted]

  defp sendable?(_outcome), do: false

  @doc """
  Starts the `exam_assigned` delivery for a freshly written assignment (`Authoring.create_assignment/2`
  result record). Only an active `user` assignment sends; `all`, `group` and `org_unit` assignments
  and inactive ones send nothing and write no row. `trigger_ref` is the assignment record id.
  Never raises (INV-8); with the flag off the mail touches nothing.

  The bell row of the same event is written for the candidate whatever the flag says (the row is
  not a mail): see the moduledoc.
  """
  @spec assigned(String.t(), term()) :: :ok
  def assigned(prefix, %{record_id: record_id, field_values: %{} = fields}) do
    with %{"assignee_type" => "user", "active" => true, "assignee_id" => user_id} <- fields,
         true <- is_binary(user_id) do
      bell_assigned(prefix, user_id, record_id, fields["exam_id"])

      if enabled?() do
        exam_id = fields["exam_id"]
        deadline = deadline_text(fields["deadline"])

        Notifications.start_delivery(
          "exam_assigned",
          user_id,
          record_id,
          fn user, prefix, tenant ->
            assignment_values(user, prefix, tenant, exam_id, deadline)
          end,
          prefix
        )
      end
    end

    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  def assigned(_prefix, _assignment), do: :ok

  # The in-app bell row of the assignment (the slice S1 of docs/status/item-audit-L-06.md).
  # Written for the candidate of an active `user` assignment only; an `all`, a `group` or an
  # `org_unit` assignment writes no row, the way the mail of the same event writes none. The row
  # carries the assignment record id as its reference. Best effort: it never raises and never
  # keeps the mail of the same event from being started.
  defp bell_assigned(prefix, user_id, assignment_id, exam_id) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      UserNotifications.notify(
        prefix,
        tenant_id,
        user_id,
        "exam_assigned",
        assignment_id,
        bell_title(exam_id, prefix, tenant_locale(tenant_id))
      )
    end

    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  # The in-app bell row of the result (the slice S2 of docs/status/item-audit-L-06.md).
  # Written for the candidate of the scored session only; the row carries the session id as its
  # reference. Best effort: it never raises and never keeps the mail of the same event from being
  # started.
  defp bell_result(prefix, user_id, session_id, exam_id) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, candidate_id} <- Ecto.UUID.cast(user_id),
         %User{} <- candidate(prefix, candidate_id) do
      UserNotifications.notify(
        prefix,
        tenant_id,
        candidate_id,
        "exam_result",
        session_id,
        bell_title(exam_id, prefix, tenant_locale(tenant_id))
      )
    end

    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  # The candidate of the session, read in the tenant's OWN schema: a row is written for a user of
  # this tenant only, the way the mail of the same event reads its recipient (INV-1). A user id of
  # another tenant (or of no tenant) writes no row.
  defp candidate(prefix, user_id) do
    Repo.get(User, user_id, prefix: prefix)
  rescue
    _exception -> nil
  catch
    _kind, _reason -> nil
  end

  # The title of the row is the name of the exam in the locale of the tenant. A title that cannot
  # be read leaves the row without one: the row itself is the notice, its title is the context.
  defp bell_title(exam_id, prefix, locale) do
    exam_title(exam_id, prefix, locale)
  rescue
    _exception -> ""
  catch
    _kind, _reason -> ""
  end

  defp tenant_locale(tenant_id) do
    case Repo.get(Tenant, tenant_id) do
      %Tenant{} = tenant -> Notifications.locale_of(tenant)
      _other -> Notifications.locale_of(nil)
    end
  end

  @doc """
  The module's per-tenant entry point, the function the generic reminder hook calls (the manifest
  key `:reminder_function`): nothing unless the flag is on and the tenant has an active `exam`
  install; then `send_reminders/2` with `now`. Never raises (INV-8).

  The platform calls it as `function(prefix, now)` (`Letflow.Scheduler.ModuleReminderSweep`): `now`
  is the clock of the sweep's pass, so the window of the reminder is the window of that pass. The
  hook runs at most once per hour per tenant, so two passes never overlap.
  """
  @spec sweep(String.t(), DateTime.t()) :: :ok
  def sweep(prefix, now \\ DateTime.utc_now()) do
    if enabled?() and installed?(prefix), do: send_reminders(prefix, now)
    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp installed?(prefix),
    do:
      match?(
        %TenantModule{},
        Repo.get_by(TenantModule, [module_id: "exam", status: :active], prefix: prefix)
      )

  @doc """
  Starts one `exam_reminder` delivery for every active `user` assignment whose deadline lies after
  `now` and at most 24 hours from it (exactly 24 h is inside, exactly `now` is not), unless the
  assignee already has a submitted, auto-submitted or grading-pending session of that exam, or any
  `exam_reminder` row exists for the assignment (even a failed or skipped one). A deadline that is
  missing or not an offset ISO 8601 string (a naive value such as `2026-11-01T10:00:00`) counts as
  no deadline. The caller is the platform's hourly sweep (`sweep/2` above); its passes do not
  overlap, because the dedupe reads the log row that the delivery task writes asynchronously.
  Never raises (INV-8).

  The pass logs one line: the schema, the clock it was given and the number of assignments it read
  (the shape of the assets sweep, `Letflow.Modules.Assets.Reminders`). The line is the evidence
  that the platform's generic hook reached this module's own function.
  """
  @spec send_reminders(String.t(), DateTime.t()) :: :ok
  def send_reminders(prefix, %DateTime{} = now) do
    if enabled?() do
      assignments = assignments(prefix)

      Logger.info(
        "exam reminder sweep: schema=#{prefix} now=#{now} assignments=#{length(assignments)}",
        schema: prefix,
        now: now,
        assignments: length(assignments)
      )

      Enum.each(assignments, &remind(prefix, &1, now))
    end

    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  def send_reminders(_prefix, _now), do: :ok

  # The active `user` assignments of the tenant: the candidates of a reminder. The window and
  # the other conditions of one assignment are decided in code, not in the query (the deadline is
  # a stored-only field).
  defp assignments(prefix) do
    from(r in Latest,
      where:
        r.entity_type == "exam_assignment" and r.deleted == false and
          fragment("?->>'assignee_type' = 'user'", r.field_values) and
          fragment("?->'active' = 'true'::jsonb", r.field_values)
    )
    |> Repo.all(prefix: prefix)
  end

  defp remind(prefix, %{record_id: assignment_id, field_values: fields}, now) do
    user_id = fields["assignee_id"]
    exam_id = fields["exam_id"]

    with true <- is_binary(user_id) and is_binary(exam_id),
         %DateTime{} = deadline <- parse_deadline(fields["deadline"]),
         true <- in_window?(deadline, now),
         false <- finished_session?(prefix, user_id, exam_id),
         false <- reminded?(prefix, assignment_id) do
      text = deadline_text(fields["deadline"])

      Notifications.start_delivery(
        "exam_reminder",
        user_id,
        assignment_id,
        fn user, prefix, tenant -> assignment_values(user, prefix, tenant, exam_id, text) end,
        prefix
      )
    end

    :ok
  rescue
    _exception -> :ok
  catch
    _kind, _reason -> :ok
  end

  defp in_window?(deadline, now),
    do: DateTime.compare(deadline, now) == :gt and DateTime.diff(deadline, now, :second) <= 86_400

  defp finished_session?(prefix, user_id, exam_id) do
    statuses = ["submitted", "auto_submitted", "grading_pending"]

    from(r in Latest,
      where:
        r.entity_type == "session" and r.deleted == false and
          fragment("?->>'user_id' = ?", r.field_values, ^user_id) and
          fragment("?->>'exam_id' = ?", r.field_values, ^exam_id) and
          fragment("?->>'status' = ANY(?)", r.field_values, ^statuses)
    )
    |> Repo.exists?(prefix: prefix)
  end

  defp reminded?(prefix, assignment_id) do
    from(d in Delivery,
      where: d.template_key == "exam_reminder" and d.trigger_ref == ^assignment_id
    )
    |> Repo.exists?(prefix: prefix)
  end

  defp parse_deadline(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, deadline, _offset} -> deadline
      _error -> nil
    end
  end

  defp parse_deadline(_value), do: nil

  defp deadline_text(value) do
    case parse_deadline(value) do
      %DateTime{} = deadline -> deadline |> DateTime.truncate(:second) |> DateTime.to_iso8601()
      nil -> ""
    end
  end

  defp assignment_values(user, prefix, tenant, exam_id, deadline) do
    %{
      "exam_title" =>
        Notifications.text(exam_title(exam_id, prefix, Notifications.locale_of(tenant))),
      "candidate_name" => candidate_name(user),
      "deadline" => deadline,
      "tenant_name" => Notifications.text(tenant && tenant.display_name)
    }
  end

  defp candidate_name(user),
    do:
      Notifications.text(
        if(user.display_name in [nil, ""], do: user.username, else: user.display_name)
      )

  defp values(user, prefix, tenant, exam_id, outcome) do
    %{
      "exam_title" =>
        Notifications.text(exam_title(exam_id, prefix, Notifications.locale_of(tenant))),
      "candidate_name" => candidate_name(user),
      "result_status" => if(outcome.passed, do: "passed", else: "failed"),
      "score_percent" => score_percent(outcome.percentage),
      "tenant_name" => Notifications.text(tenant && tenant.display_name)
    }
  end

  defp score_percent(percentage) when is_number(percentage),
    do: :erlang.float_to_binary(Float.round(percentage * 1.0, 1), decimals: 1)

  defp score_percent(_other), do: ""

  defp exam_title(exam_id, prefix, locale) do
    with {:ok, %{field_values: %{"title" => title}}} <- Latest.get(exam_id, "exam", prefix) do
      localized(title, locale)
    else
      _other -> ""
    end
  end

  defp localized(title, _locale) when is_binary(title), do: title

  defp localized(%{} = title, locale) do
    Enum.find_value([locale | @locales], "", fn key ->
      case Map.get(title, key) do
        value when is_binary(value) and value != "" -> value
        _other -> nil
      end
    end)
  end

  defp localized(_title, _locale), do: ""
end
