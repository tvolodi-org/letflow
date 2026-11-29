defmodule Letflow.Definitions.PlatformCallPersonTaintRefusedTest do
  @moduledoc """
  T-3353: the taint through a read-only catalogue step -- the second half of the
  person-source rule of decision 0094 (b).

  A write-like catalogue call may read no variable a human task of the same graph may
  write. The rule compared the NAMES of the variables, so it did not ask where a value
  CAME from, and a person's value could reach a write-like call THROUGH a read-only
  step:

      start -> human task (writes "slug")
            -> platform.validate_registration (reads "slug", writes "normalized_slug")
            -> tenant.create (reads "normalized_slug")

  Decision 0094 (b) allows "earlier platform-step outputs" and says "never a human
  task's completer": the chain meets the first and defeats the second.

  ## The class, not the example

  The class is closed over the COMPILED CATALOGUE: every READ-ONLY entry that has
  outputs is a carrier, and the table below names them. The probes read the catalogue
  and each entry's own declarations, so a new read-only entry joins the probe
  automatically:

  | read-only entry | outputs |
  |---|---|
  | `platform.validate_registration` | `normalized_slug`, `email_domain` |
  | `definition.promote_check` | `source_version`, `plan_digest`, `plan_entry_count`, `target_active_version` |
  | `tenant.validate` | (none -- it carries nothing, so it is no carrier) |

  The WRITE-LIKE entries are the targets: each carrier is paired with each target, so
  no single example stands for the class. The MODULE family has no read-only entry in
  the compiled catalogue, so the module fence is asked of the same graph at the end
  (the rule is the same one; the fence is the module's own).

  ## The doors

  The refusal is at ACTIVATION and at every other switch-on door: reactivate, version
  rollback and promotion apply. The dispatch guard refuses the same shape at run time
  (a version switched on before the rule existed may still carry it).

  `async: false`: the platform tenant pin is application configuration, which is
  VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.Promotion
  alias Letflow.Definitions.Reactivation
  alias Letflow.PlatformFunctions.Catalog
  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.Guard
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx

  setup do
    tenant = Fx.tenant!("t3353-taint")
    PlatformFx.pin!(tenant.tenant_id)

    admin = Fx.user!(tenant.schema_name, "admin")
    Fx.platform_admin!(tenant.schema_name, admin)

    activator =
      Activator.from_auth_context(%{user_id: admin.id, roles: ["PLATFORM_ADMIN"]}, true)

    %{tenant: tenant, prefix: tenant.schema_name, admin: admin, activator: activator}
  end

  # ── the catalogue ──────────────────────────────────────────────────────────────────────

  # The read-only entries that HAVE outputs: the only steps that can carry a person's
  # value into a later step. The MODULE family has no read-only entry today, so it
  # carries nothing; the module fence is asked of the same graph further down.
  defp carriers do
    Catalog.list(platform_tenant?: true)
    |> Enum.filter(fn entry ->
      not Entry.module_family?(entry) and not Entry.write_like?(entry) and entry.outputs != []
    end)
  end

  # The write-like entries: the steps whose input must never carry a person's value.
  defp targets do
    Catalog.list(platform_tenant?: true)
    |> Enum.filter(fn entry -> not Entry.module_family?(entry) and Entry.write_like?(entry) end)
  end

  # ── the graph ──────────────────────────────────────────────────────────────────────────

  defp node(id, type, attributes \\ %{}),
    do: %{"id" => id, "node_type" => type, "attributes" => attributes}

  defp edge(source, target),
    do: %{"id" => "#{source}-#{target}", "source" => source, "target" => target}

  # START -> human task -> the read-only carrier -> the write-like target -> END.
  # The human task writes the variable the carrier reads; the carrier writes the
  # variable the target reads.
  #
  # `person_var` is the variable the HUMAN task writes. It is the carrier's own first
  # input by default -- the tainted case. A name of its own makes the carrier read a
  # variable no human task may write: the clean case.
  defp tainted_graph(carrier, target, person_var \\ nil) do
    {input, output} = pair(carrier, target)
    read_var = hd(carrier.inputs).name
    person_var = person_var || read_var

    %{
      "nodes" => [
        node("start", "START"),
        node("human", "HUMAN_TASK", %{"role" => "REVIEWER", "completer_inputs" => [person_var]}),
        node("read", "SERVICE_TASK", %{"platform_call" => carrier_call(carrier, read_var, output)}),
        node("write", "SERVICE_TASK", %{"platform_call" => target_call(target, input, output)}),
        node("end", "END")
      ],
      "edges" => [
        edge("start", "human"),
        edge("human", "read"),
        edge("read", "write"),
        edge("write", "end")
      ]
    }
  end

  # The pair of the tainted variable: the carrier's output that enters the target and the
  # target's input it enters through. The NATURAL mapping comes first (an output and an
  # input of the same name -- `definition.promote_check` -> `definition.promote` via
  # `source_version`), then the first pair of the same type family.
  defp pair(carrier, target) do
    natural =
      Enum.find(target.inputs, fn input ->
        Enum.any?(
          carrier.outputs,
          &(&1.name == input.name and family(&1.type) == family(input.type))
        )
      end)

    case natural do
      nil ->
        input = hd(target.inputs)

        case Enum.find(carrier.outputs, &(family(&1.type) == family(input.type))) do
          nil -> nil
          output -> {input, output}
        end

      input ->
        {input, Enum.find(carrier.outputs, &(&1.name == input.name))}
    end
  end

  # The carrier reads the person's value through its FIRST input; its other inputs are
  # designer constants (a constant is a signed, person-free source). It writes the ONE
  # output that enters the target.
  defp carrier_call(carrier, read_var, output) do
    {chosen, rest} = split_first(carrier.inputs)

    call(
      carrier,
      args_for([chosen | rest], chosen, read_var),
      %{read_var => type_name(chosen.type)},
      %{output.name => type_name(output.type)}
    )
  end

  # The target reads the tainted variable through `input`; its other inputs are designer
  # constants, so the only variable it reads is the tainted one.
  defp target_call(target, input, output) do
    args =
      Map.new(target.inputs, fn i ->
        source =
          if i == input,
            do: %{"var" => output.name},
            else: %{"const" => "fixed-#{i.name}"}

        {i.name, source}
      end)

    call(
      target,
      args,
      %{output.name => type_name(output.type)},
      Map.new(target.outputs, &{&1.name, type_name(&1.type)})
    )
  end

  # The `platform_call` attribute of a step: the function, the arguments, and the TYPED
  # MAPPING the step mapping rule checks. The reads and the writes are keyed by the
  # VARIABLE names the step reads and writes -- not by the names of the catalogue's
  # inputs, which is what the step mapping rule compares against.
  defp call(entry, args, reads, writes) do
    %{
      "function" => entry.name,
      "args" => args,
      "reads" => reads,
      "writes" => writes
    }
  end

  defp args_for(inputs, chosen, var) do
    Map.new(inputs, fn input ->
      source =
        if input == chosen,
          do: %{"var" => var},
          else: %{"const" => "fixed-#{input.name}"}

      {input.name, source}
    end)
  end

  defp split_first([]), do: {nil, []}
  defp split_first([first | rest]), do: {first, rest}

  # The JSON-Schema type name of a catalogue type. A uuid is a string in the instance
  # variables, so it is declared as one.
  defp type_name(:string), do: "string"
  defp type_name(:uuid), do: "string"
  defp type_name(:number), do: "number"
  defp type_name(:integer), do: "integer"
  defp type_name(:boolean), do: "boolean"
  defp type_name(:object), do: "object"
  defp type_name(:array), do: "array"
  defp type_name(_other), do: "string"

  defp family(:string), do: :string
  defp family(:uuid), do: :string
  defp family(:number), do: :numeric
  defp family(:integer), do: :numeric
  defp family(:boolean), do: :boolean
  defp family(:object), do: :object
  defp family(:array), do: :array
  defp family(_other), do: :unknown

  defp unique_name, do: "pcf-taint-#{System.unique_integer([:positive])}"

  # An ACTIVE definition carrying `graph`: written straight to the table, because the
  # activation fence refuses it -- which is the point (a version switched on before the
  # rule existed is still active).
  defp active_definition!(prefix, graph, name) do
    draft = Fx.definition!(prefix, graph, name)

    {1, _} =
      Repo.update_all(
        from(d in ProcessDefinition, where: d.id == ^draft.id),
        [set: [status: :active]],
        prefix: prefix
      )

    Repo.get!(ProcessDefinition, draft.id, prefix: prefix)
  end

  # An ACTIVE definition written straight into the table, the way a row of an older
  # build looks: the creation fence of a company tenant refuses a platform call today,
  # but a row that predates the rule is there all the same.
  defp forced_row!(prefix, graph, name) do
    {:ok, row} =
      %ProcessDefinition{}
      |> ProcessDefinition.create_changeset(%{
        name: name,
        version: "1",
        graph: graph,
        created_by: Ecto.UUID.generate()
      })
      |> Repo.insert(prefix: prefix)

    {1, _} =
      Repo.update_all(
        from(d in ProcessDefinition, where: d.id == ^row.id),
        [set: [status: :active]],
        prefix: prefix
      )

    Repo.get!(ProcessDefinition, row.id, prefix: prefix)
  end

  # ── the probes ──────────────────────────────────────────────────────────────────────────

  test "the class: every read-only entry that has outputs carries a person's value into every write-like entry, and the activation refuses it",
       ctx do
    carriers = carriers()
    targets = targets()

    assert carriers != [], "the catalogue must hold a read-only entry with outputs"
    assert targets != [], "the catalogue must hold a write-like entry"

    for carrier <- carriers, target <- targets do
      {input, output} = pair(carrier, target)

      assert input != nil and output != nil,
             "#{carrier.name} -> #{target.name}: the pair must carry a variable"

      draft = Fx.definition!(ctx.prefix, tainted_graph(carrier, target), unique_name())

      assert {:error, {:platform_calls_invalid, violations}} =
               Definitions.activate(draft.id, prefix: ctx.prefix, activator: ctx.activator),
             "#{carrier.name} -> #{target.name} must be refused at activation"

      assert %{node_id: "write", index: 0, code: :platform_call_input_source_refused} in violations,
             "#{carrier.name} -> #{target.name} must be refused for the taint"

      assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.prefix).status == :draft
    end
  end

  test "a read-only step that reads no person's value taints nothing", ctx do
    carrier = hd(carriers())
    target = hd(targets())

    # The human task writes a variable the carrier does NOT read: the carrier's output
    # is then a value of the platform's own making.
    draft =
      Fx.definition!(
        ctx.prefix,
        tainted_graph(carrier, target, "another_person_value"),
        unique_name()
      )

    assert {:ok, _} = Definitions.activate(draft.id, prefix: ctx.prefix, activator: ctx.activator)
  end

  test "the start form's own values are not a taint (T-3301 stays as it is)", ctx do
    carrier = hd(carriers())
    target = hd(targets())
    person_var = hd(carrier.inputs).name

    graph = tainted_graph(carrier, target, person_var)

    # The ONE start-form task, right after START: its values are typed by a person who
    # holds the calls' permissions, so they stay a start source.
    graph =
      Map.update!(graph, "nodes", fn nodes ->
        Enum.map(nodes, fn node ->
          if node["id"] == "human" do
            node("human", "HUMAN_TASK", %{
              "role" => "PLATFORM_ADMIN",
              "assignee_type" => "STARTER",
              "start_form" => true,
              "completer_inputs" => [person_var]
            })
          else
            node
          end
        end)
      end)

    draft = Fx.definition!(ctx.prefix, graph, unique_name())

    assert {:ok, _} = Definitions.activate(draft.id, prefix: ctx.prefix, activator: ctx.activator)
  end

  test "the second door (reactivate) refuses the tainted graph", ctx do
    carrier = hd(carriers())
    target = hd(targets())

    definition = active_definition!(ctx.prefix, tainted_graph(carrier, target), unique_name())

    assert {:ok, [_]} = Reactivation.mark_definition(definition.id, :activator_absent, ctx.prefix)

    assert {:error, {:platform_calls_invalid, violations}} =
             Definitions.reactivate(definition.id, prefix: ctx.prefix, activator: ctx.activator)

    assert %{node_id: "write", index: 0, code: :platform_call_input_source_refused} in violations
  end

  test "the rollback door refuses the tainted graph", ctx do
    carrier = hd(carriers())
    target = hd(targets())
    key = unique_name()

    # The tainted version was switched on before the rule existed: it is active.
    tainted = active_definition!(ctx.prefix, tainted_graph(carrier, target), key)

    # A clean second version, switched on the ordinary way.
    clean =
      Fx.version!(
        ctx.prefix,
        Fx.graph(
          Fx.call("tenant.create", %{
            "slug" => %{"const" => "acme"},
            "name" => %{"const" => "Acme"}
          })
        ),
        key,
        "2"
      )

    assert {:ok, _} =
             Definitions.activate(clean.id, prefix: ctx.prefix, activator: ctx.activator)

    assert {:error, {:platform_calls_invalid, violations}} =
             Definitions.rollback_definition_version(key, "1", Ecto.UUID.generate(),
               prefix: ctx.prefix,
               activator: ctx.activator,
               permission_checker: fn _actor, _tenant -> true end,
               event_appender: fn _attrs, _prefix -> {:ok, %{event_id: Ecto.UUID.generate()}} end
             )

    assert %{node_id: "write", index: 0, code: :platform_call_input_source_refused} in violations
    assert Repo.get!(ProcessDefinition, tainted.id, prefix: ctx.prefix).status != :active
  end

  test "the promotion door refuses the tainted graph", ctx do
    source = Fx.tenant!("t3353-promo-src")
    carrier = hd(carriers())
    target = hd(targets())

    # The tainted version was switched on before the rule existed: the row is written
    # straight into the table (a company tenant may not hold a platform call today),
    # and it is ACTIVE in the SOURCE tenant.
    tainted = forced_row!(source.schema_name, tainted_graph(carrier, target), unique_name())

    # The promotion copies the graph into the TARGET tenant (the platform tenant here),
    # where the fence runs again.
    assert {:error, {:platform_calls_invalid, violations}} =
             Promotion.promote_active_definition(
               ctx.admin.id,
               source.tenant_id,
               ctx.tenant.tenant_id,
               tainted.name,
               permission_checker: fn _actor, _tenant -> true end,
               tenant_classifier: fn _tenant -> :test end,
               event_appender: fn _attrs, _prefix -> {:ok, %{event_id: Ecto.UUID.generate()}} end,
               activator: ctx.activator
             )

    assert %{node_id: "write", index: 0, code: :platform_call_input_source_refused} in violations
  end

  test "the dispatch guard refuses a graph that carries a tainted write-like call", ctx do
    carrier = hd(carriers())
    target = hd(targets())

    definition = active_definition!(ctx.prefix, tainted_graph(carrier, target), unique_name())

    assert {:error, :platform_call_input_source_refused} =
             Guard.authorize_dispatch(
               definition: definition,
               prefix: ctx.prefix,
               tenant_id: ctx.tenant.tenant_id,
               function: target.name
             )
  end

  test "the module fence asks the same rule of the same graph" do
    carrier = hd(carriers())
    {_input, output} = pair(carrier, hd(targets()))
    read_var = hd(carrier.inputs).name

    # The module family's own entry: a WRITE-LIKE one, so it is a target of the taint.
    module_entry = Enum.find(Catalog.list(platform_tenant?: true), &Entry.module_family?/1)
    assert module_entry != nil, "the catalogue must hold a module entry"

    human = %Graph.Node{
      id: "human",
      node_type: :HUMAN_TASK,
      attributes: %{"role" => "REVIEWER", "completer_inputs" => [read_var]}
    }

    platform = %Graph.Node{
      id: "read",
      node_type: :SERVICE_TASK,
      attributes: %{"platform_call" => carrier_call(carrier, read_var, output)}
    }

    module = %Graph.Node{
      id: "write",
      node_type: :SERVICE_TASK,
      attributes: %{"module_call" => module_call(module_entry, output)}
    }

    nodes = [human, platform, module]

    # The module fence asks the taint of the WHOLE graph, so the read-only platform step
    # carries the person's value into the module step.
    assert [%{code: :module_call_input_source_refused}] =
             ModuleCalls.source_violations(module, nodes)

    # The same graph without the person's value taints nothing.
    clean_human = %{human | attributes: %{"role" => "REVIEWER", "completer_inputs" => ["other"]}}

    assert [] == ModuleCalls.source_violations(module, [clean_human, platform, module])
  end

  # The `module_call` attribute of the module step: the arguments of the module entry, one
  # of them the tainted variable.
  defp module_call(entry, output) do
    chosen = Enum.find(entry.inputs, & &1.required)

    args =
      Map.new(entry.inputs, fn input ->
        source =
          if input == chosen,
            do: %{"var" => output.name},
            else: %{"const" => "fixed-#{input.name}"}

        {input.name, source}
      end)

    %{"function" => entry.name, "args" => args}
  end
end
