defmodule Letflow.PlatformProcesses.ProblemReportDefinition do
  @moduledoc """
  The DOCUMENT of `platform.handle_problem_report` version "1" (T-3027, BP-PLATFORM-12 G2;
  the design record `docs/design-bp-platform-12.md` sections 2, 4, 6 and 10): the platform owner
  handles ONE problem report as a tracked, retryable unit of work. Seeded like
  `TenantLifecycleDefinition` (`Letflow.PlatformProcesses.Seed`, `definition:` option).

  ## The graph

      start -> read_report   (platform_call `problem_report.read`)
            -> handle        (HUMAN_TASK, role PLATFORM_ADMIN)
            -> confirm_closed (platform_call `problem_report.require_closed`)
            -> notify         (NOTIFICATION step, template `problem_report_handled`)
            -> end

  The process does NOT replace the inbox routes: the owner still DECIDES the report there
  (`POST /api/v1/platform-problem-reports/:id/decision`). The process only adds the tracked
  unit of work around that decision: the read tells the owner which report it is, the closing
  check refuses an instance that was finished before the decision, and the notice tells the
  owner that the report was handled.

  ## The start variables and who may start

  `report_id` (the report the owner is about to handle) and `notify_email` (the address the
  receipt goes to). The start permission is `ProblemReportsManage`, the catalogue's own: a
  caller outside the platform tenant, or a caller in it without the atom, gets the answer for
  an UNKNOWN definition (INV-5) and nothing is written.

  ## The human task is addressed by ROLE only

  `required_permission` on a HUMAN_TASK must name a TENANT-scope permission
  (`Letflow.Definitions.Graph.check_required_permission/1`), and `:ProblemReportsManage` is
  PLATFORM scope -- so the task names no permission and carries the ROLE `PLATFORM_ADMIN`
  instead (the design record's open decision D3). The authority of the decision stays on the
  route that makes it (`Letflow.ProblemReports.Inbox.decide/3`, whose own audit names the
  person from the auth context).

  ## The completer decides nothing

  The task's form carries ONE free-text field (`comment`), and no platform step reads it: the
  two catalogue calls take `report_id` from the START only, and the notification step reads
  the number and the status the read step wrote. A person behind the task therefore cannot
  decide what the platform steps read (the T-2430 rule carried over by source class) and
  cannot change the report the process is about.

  ## The two calls are READ-ONLY

  `problem_report.read` and `problem_report.require_closed` are read-only catalogue entries,
  so the graph carries no write-like call: the foreign-source rule, the taint rule and the
  write rules of `Letflow.Definitions.PlatformCalls` all hold without an exception.

  ## The closing check is retryable by design

  `problem_report.require_closed` refuses an open report with `platform_call_report_not_closed`
  and the instance goes to ERROR; the owner decides the report and the existing retry
  (`Letflow.Instances.StepRetry`) re-runs only that step.
  """

  alias Letflow.PlatformFunctions.ProblemReportFamily

  @name "platform.handle_problem_report"
  @version "1"
  @start_permission "ProblemReportsManage"
  @template_key "problem_report_handled"
  @description "Handle one problem report: read it, decide it in the owner inbox, confirm it is closed, tell the owner."

  @spec name() :: String.t()
  def name, do: @name

  @spec version() :: String.t()
  def version, do: @version

  @spec description() :: String.t()
  def description, do: @description

  @spec start_permission() :: String.t()
  def start_permission, do: @start_permission

  @doc "The graph. Pure."
  @spec graph() :: map()
  def graph do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        call_node("read_report", "problem_report.read", %{"report_id" => %{"var" => "report_id"}}),
        handle_node(),
        call_node("confirm_closed", "problem_report.require_closed", %{
          "report_id" => %{"var" => "report_id"}
        }),
        notify_node(),
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        edge("e1", "start", "read_report"),
        edge("e2", "read_report", "handle"),
        edge("e3", "handle", "confirm_closed"),
        edge("e4", "confirm_closed", "notify"),
        edge("e5", "notify", "end")
      ]
    }
  end

  @doc """
  The typed context: the two start variables, the two the read step writes and the one the
  human task's form writes. A step may not touch a variable this list does not declare
  (`Letflow.Definitions.StepMapping`).
  """
  @spec variable_schemas() :: [%{variable_key: String.t(), json_schema: map()}]
  def variable_schemas do
    [
      %{variable_key: "report_id", json_schema: %{"type" => "string"}},
      %{variable_key: "notify_email", json_schema: %{"type" => "string"}},
      %{variable_key: "report_status", json_schema: %{"type" => "string"}},
      %{variable_key: "report_number", json_schema: %{"type" => "string"}},
      %{variable_key: "comment", json_schema: %{"type" => "string"}}
    ]
  end

  @doc "The attributes of a definition of this document (no `created_by`)."
  @spec attrs() :: map()
  def attrs do
    %{
      name: @name,
      version: @version,
      description: @description,
      graph: graph(),
      start_permission: @start_permission
    }
  end

  # The human task: the owner's own step (one-person platform company -- no step needs a
  # second person, the owner checklist item 10). It carries the ROLE and no permission: the
  # only permission that fits is PLATFORM scope and the graph check refuses that on a
  # HUMAN_TASK (the design record's open decision D3).
  #
  # The form has ONE free-text field. No platform step reads it: the completer's own words
  # stay in the instance and decide nothing (the T-2430 rule).
  defp handle_node do
    %{
      "id" => "handle",
      "node_type" => "HUMAN_TASK",
      "attributes" => %{
        "role" => "PLATFORM_ADMIN",
        "form_schema" => %{
          "type" => "object",
          "properties" => %{"comment" => %{"type" => "string"}}
        }
      }
    }
  end

  # The notification step: the registered template, the recipient read from a START variable
  # and the two values the read step wrote. The recipient is NEVER a constant: an address in
  # the stored definition would be personal data the platform does not store (INV-4).
  defp notify_node do
    %{
      "id" => "notify",
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "notify" => %{
          "template_key" => @template_key,
          "recipient" => %{"var" => "notify_email"},
          "values" => %{
            "report_number" => %{"var" => "report_number"},
            "report_status" => %{"var" => "report_status"}
          }
        }
      }
    }
  end

  # Every edge of the graph is unconditional: the process has one path, and the closing
  # check is what refuses an instance that was finished before the decision.
  defp edge(id, source, target), do: %{"id" => id, "source" => source, "target" => target}

  # Every argument is a variable of the same name, read with the catalogue input's own type;
  # the step writes the outputs the function answers.
  defp call_node(id, function, args) do
    entry = Enum.find(ProblemReportFamily.entries(), &(&1.name == function))

    %{
      "id" => id,
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "platform_call" => %{
          "function" => function,
          "args" => args,
          "reads" => Map.new(entry.inputs, &{&1.name, type_name(&1.type)}),
          "writes" => Map.new(entry.outputs, &{&1.name, type_name(&1.type)})
        }
      }
    }
  end

  # A uuid is a string in the instance variables.
  defp type_name(:boolean), do: "boolean"
  defp type_name(type) when type in [:string, :uuid], do: "string"
end
