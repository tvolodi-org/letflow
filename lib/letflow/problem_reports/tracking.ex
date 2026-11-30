defmodule Letflow.ProblemReports.Tracking do
  @moduledoc """
  The BINDING between a problem report and the tracking INSTANCE of
  `platform.handle_problem_report` (T-3028, BP-PLATFORM-12 G3; the design record
  `docs/design-bp-platform-12.md` sections 2, 4 and 10).

  The owner of the platform company handles a report as a tracked unit of work: the inbox row
  gets a "Track this report" action, and the row then shows the state of the instance and of
  its open task. The process does not replace the inbox routes -- the owner still DECIDES the
  report there (`POST /api/v1/platform-problem-reports/:id/decision`); the process only wraps
  that decision in a retryable unit of work.

  ## One instance per report

  The instance is found by the REPORT it was started for, never by a list of the platform
  tenant's instances:

    * the CORRELATION KEY of the start is `problem-report:<report_id>` -- an indexed
      exact match, so the join survives a new version of the definition and never scans the
      instance table;
    * the IDEMPOTENCY KEY of the start is the report id alone, so a second click on the same
      report is a REPLAY of the first start (the engine answers the first instance) and never
      a second instance.

  ## Where the state is read

  `for_reports/1` reads the instances of the given reports with ONE query and their open tasks
  with ONE more. The inbox list the screen already reads carries the result (the design
  record's "one read of instance state per report"): reading `routers/instances` showed that
  no instance read filters by definition key or by a start variable -- the generic instance
  list filters by `definition_id` and answers every instance of the tenant -- so the join
  rides on the inbox read instead of on a second request per row.

  ## The receipt address

  The notification step of the definition sends a receipt to `notify_email`, a START variable.
  The address is the OWNER's own (read from the user record of the caller in the platform
  schema) and never a constant of the stored definition (INV-4). A caller without an address
  gets a typed error, not a start without a recipient.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity
  alias Letflow.PlatformProcesses
  alias Letflow.PlatformTenant
  alias Letflow.Repo

  @correlation_prefix "problem-report:"

  # A report id is a uuid: 36 bytes with the dashes.
  @max_report_id_bytes 36

  @doc """
  The join key of a report: the correlation key of its tracking instance.

  The prefix keeps the key apart from every other correlation key of the platform tenant
  (the tenant registration starts carry none, and a report id is never a slug).
  """
  @spec correlation_key(String.t()) :: String.t()
  def correlation_key(report_id) when is_binary(report_id), do: @correlation_prefix <> report_id

  @doc """
  Starts the tracking instance of `report_id` for the caller.

  `opts` carries the caller's identity and the server-side request context:

    * `:actor_id` -- the person who starts it (the audit actor);
    * `:auth_context` -- the request context the start permission is evaluated against.

  The answer is the engine's own: `{:ok, %{instance_id:, status:, replayed?}}` with the state
  in the UPPERCASE vocabulary of the instance reads, or a typed error. A caller without the
  platform-scope atom gets the answer for an UNKNOWN definition (INV-5) and nothing is
  written.
  """
  @spec start(String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def start(report_id, opts) when is_binary(report_id) and is_list(opts) do
    with :ok <- well_formed_id(report_id),
         {:ok, prefix} <- PlatformTenant.platform_prefix(),
         {:ok, actor_id} <- fetch_actor(opts),
         {:ok, notify_email} <- notify_email(actor_id, prefix) do
      form = %{
        report_id: report_id,
        notify_email: notify_email,
        correlation_key: correlation_key(report_id)
      }

      case PlatformProcesses.start_handle_problem_report(form,
             actor_id: actor_id,
             idempotency_key: PlatformProcesses.handle_problem_report_start_key(report_id),
             auth_context: Keyword.get(opts, :auth_context)
           ) do
        {:ok, result} ->
          body = %{
            "instance_id" => result.instance_id,
            "status" => instance_status(Map.get(result, :status))
          }

          # A replay (the second click of the same owner on the same report) says so; a first
          # start does not carry the key at all (the shape of the pilot's own start answer).
          body =
            if Map.get(result, :replayed) == true,
              do: Map.put(body, "replayed", true),
              else: body

          {:ok, body}

        {:error, reason} ->
          {:error, reason}
      end
    else
      {:error, reason} -> {:error, reason}
      :error -> {:error, :platform_tenant_not_configured}
    end
  end

  @doc """
  The tracking state of the given reports: `%{report_id => tracking}`.

  The tracking is `nil` for a report nobody tracked. It carries the instance id, the state of
  the instance (`ACTIVE`, `COMPLETED`, `CANCELLED`, `ERROR`) and the open task of the instance,
  if it has one (`node_id` and the state of the task).

  Every read is made in the PLATFORM schema: the reports and the instances of the platform
  process live there (INV-1). An empty list answers an empty map without a query.
  """
  @spec for_reports([String.t()]) :: {:ok, map()} | {:error, term()}
  def for_reports(report_ids) when is_list(report_ids) do
    case PlatformTenant.platform_prefix() do
      {:ok, prefix} -> {:ok, read(prefix, report_ids)}
      :error -> {:error, :platform_tenant_not_configured}
    end
  end

  defp read(_prefix, []), do: %{}

  defp read(prefix, report_ids) do
    keys = Enum.map(report_ids, &correlation_key/1)

    instances =
      Repo.all(
        from(p in InstanceProjection,
          where: p.correlation_key in ^keys,
          select: %{id: p.instance_id, status: p.status, key: p.correlation_key}
        ),
        prefix: prefix
      )

    tasks = open_tasks(prefix, Enum.map(instances, & &1.id))

    Map.new(instances, fn instance ->
      {report_id_of(instance.key), tracking(instance, tasks)}
    end)
  end

  # The open task of every given instance, in ONE query: the platform tenant holds one
  # tracking instance per report, and a row of the inbox shows the task that waits there.
  defp open_tasks(_prefix, []), do: %{}

  defp open_tasks(prefix, instance_ids) do
    Repo.all(
      from(t in Task,
        where: t.instance_id in ^instance_ids and t.status == :pending,
        select: %{instance_id: t.instance_id, node_id: t.node_id, status: t.status}
      ),
      prefix: prefix
    )
    |> Enum.reduce(%{}, fn task, acc -> Map.put(acc, task.instance_id, task) end)
  end

  defp tracking(instance, tasks) do
    task = Map.get(tasks, instance.id)

    %{
      "instance_id" => instance.id,
      "status" => instance_status(instance.status),
      "task" =>
        if task do
          %{
            "node_id" => task.node_id,
            "status" => task_status(task.status)
          }
        end
    }
  end

  # The report id the correlation key carries: the key is `<prefix><report_id>`.
  defp report_id_of(key) when is_binary(key) do
    key
    |> String.replace_prefix(@correlation_prefix, "")
  end

  # The instance reads answer the state in UPPERCASE (`ACTIVE`, `COMPLETED`).
  defp instance_status(:active), do: "ACTIVE"
  defp instance_status(:completed), do: "COMPLETED"
  defp instance_status(:cancelled), do: "CANCELLED"
  defp instance_status(:error), do: "ERROR"
  defp instance_status(other) when is_binary(other), do: String.upcase(other)
  defp instance_status(_other), do: "UNKNOWN"

  defp task_status(:pending), do: "PENDING"
  defp task_status(:completed), do: "COMPLETED"
  defp task_status(:cancelled), do: "CANCELLED"
  defp task_status(other) when is_binary(other), do: String.upcase(other)
  defp task_status(_other), do: "UNKNOWN"

  defp fetch_actor(opts) do
    case Keyword.get(opts, :actor_id) do
      actor_id when is_binary(actor_id) and actor_id != "" -> {:ok, actor_id}
      _other -> {:error, :missing_actor_id}
    end
  end

  # The id of a report is a uuid. The BYTE BOUND comes first, before the per-character work
  # of the cast (the byte-bound-first rule of INV-8), and a malformed id answers exactly
  # like an unknown one: no such report exists, and the answer never says more than that.
  defp well_formed_id(id) do
    if byte_size(id) > @max_report_id_bytes do
      {:error, :not_found}
    else
      case Ecto.UUID.cast(id) do
        {:ok, _uuid} -> :ok
        _other -> {:error, :not_found}
      end
    end
  end

  # The receipt goes to the OWNER's own address, read from the user record in the platform
  # schema. A caller without one is refused with a typed error: the notification step of the
  # definition needs a recipient (INV-4), and a start without one would end in a broken
  # instance.
  defp notify_email(actor_id, prefix) do
    case Identity.get_user(actor_id, prefix: prefix) do
      {:ok, %{email: email}} when is_binary(email) and email != "" -> {:ok, email}
      _other -> {:error, :missing_notify_email}
    end
  end
end
