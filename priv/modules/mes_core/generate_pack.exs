# Generates priv/modules/mes_core/pack.json from the entity-definition documents under
# priv/modules/mes_core/entity_definitions/ (MES M2), as priv/modules/locations/generate_pack.exs does.
# pack.json is committed and this script is the only thing that may write it.
#
# Run with:  MIX_ENV=test mix run --no-start priv/modules/mes_core/generate_pack.exs
#
# Pure content assembly. Reads no database and writes nothing but pack.json.

pack_dir = Path.join([File.cwd!(), "priv", "modules", "mes_core"])
definitions_dir = Path.join(pack_dir, "entity_definitions")

# The parent first: a foreign key needs its table.
entity_types =
  ~w(mes_recipe mes_recipe_version mes_recipe_line mes_work_order mes_batch_record mes_deviation mes_signature mes_qc_sample mes_qc_result)

# Whitelists mirror solution_pack.ex's atomize_definition_json/1, only to compute the logical-shape digest.
keys = fn names -> Map.new(names, &{Atom.to_string(&1), &1}) end
top_keys = keys.(~w(name display_name description fields indexes foreign_keys constraints)a)
field_keys = keys.(~w(name type required queried enum_values default)a)
fk_keys = keys.(~w(name field references_entity references_field)a)
constraint_keys = keys.(~w(name type fields)a)
field_types = ~w(string integer boolean date datetime enum)a |> Map.new(&{Atom.to_string(&1), &1})

translate = fn raw, whitelist ->
  Map.new(raw, fn {k, v} -> {Map.fetch!(whitelist, k), v} end)
end

atomize = fn raw ->
  top = translate.(raw, top_keys)

  fields =
    Enum.map(top.fields, fn f ->
      f |> then(&translate.(&1, field_keys)) |> Map.update!(:type, &Map.fetch!(field_types, &1))
    end)

  top
  |> Map.put(:fields, fields)
  |> Map.update(:foreign_keys, [], fn l -> Enum.map(l, &translate.(&1, fk_keys)) end)
  |> Map.update(:constraints, [], fn l ->
    Enum.map(l, fn c -> c |> then(&translate.(&1, constraint_keys)) |> Map.put(:type, :unique) end)
  end)
  |> then(fn t ->
    Map.reject(t, fn {k, v} -> k in [:foreign_keys, :constraints] and v == [] end)
  end)
end

packed =
  Enum.map(entity_types, fn entity_type ->
    raw = definitions_dir |> Path.join("#{entity_type}.json") |> File.read!() |> Jason.decode!()
    atomised = atomize.(raw)
    :ok = Letflow.Entities.Definition.Validator.validate(atomised)

    logical_shape_version =
      atomised
      |> Letflow.Entities.Definition.Shape.logical_shape_of()
      |> Base.encode16(case: :lower)

    # Stable content-derived id in UUID text shape (source provenance only, never persisted as the row id).
    h =
      :crypto.hash(:sha256, "letflow-mes-core:" <> entity_type)
      |> binary_part(0, 16)
      |> Base.encode16(case: :lower)

    id =
      [0..7, 8..11, 12..15, 16..19, 20..31]
      |> Enum.map_join("-", &binary_part(h, &1.first, Enum.count(&1)))

    %{
      "entity_definition_id" => id,
      "name" => Map.fetch!(raw, "name"),
      "display_name" => Map.fetch!(raw, "display_name"),
      "logical_shape_version" => logical_shape_version,
      "definition_json" => raw
    }
  end)

# REQ-929 (MES M4b): the one movement process. The gateway picks the task by the start variable
# `batch_event`; each task carries the mes_core event line and the stock batch line (decision 0082).
# The task is a `module_task`: only the mes_core routes move it.
event_line = %{
  "module" => "mes_core",
  "handler" => "post_batch_event",
  "args" => %{
    "batch_record_id" => %{"var" => "batch_record_id"},
    "event" => %{"var" => "batch_event"},
    "document_type" => %{"var" => "document_type"},
    "document_id" => %{"var" => "document_id"}
  }
}

stock_line = fn handler ->
  %{
    "module" => "stock",
    "handler" => handler,
    "args" =>
      Map.new(~w(document_id document_type version_no org_unit_id mark posting), fn name ->
        {name, %{"var" => name}}
      end)
  }
end

movement_task = fn id, handler ->
  %{
    "id" => id,
    "node_type" => "HUMAN_TASK",
    "attributes" => %{
      "role" => "TENANT_ADMIN",
      "required_permission" => "MesBatchPost",
      "module_task" => true,
      "module_writes" => [event_line, stock_line.(handler)]
    }
  }
end

batch_movement_definition = %{
  "definition_id" => "00501000-0000-0040-0090-000000000929",
  "process_key" => "mes_batch_movement",
  "version" => "1.0.0",
  "graph" => %{
    "nodes" => [
      %{"id" => "start", "node_type" => "START"},
      %{"id" => "gw_event", "node_type" => "EXCLUSIVE_GATEWAY"},
      movement_task.("consume", "post_batch_consume"),
      movement_task.("produce", "post_batch_produce"),
      %{"id" => "end", "node_type" => "END"}
    ],
    "edges" => [
      %{"id" => "e1", "source" => "start", "target" => "gw_event"},
      %{
        "id" => "e2",
        "source" => "gw_event",
        "target" => "consume",
        "condition" => "batch_event == \"consume\""
      },
      %{"id" => "e3", "source" => "gw_event", "target" => "produce", "is_default" => true},
      %{"id" => "e4", "source" => "consume", "target" => "end"},
      %{"id" => "e5", "source" => "produce", "target" => "end"}
    ]
  }
}

document = %{
  "pack_id" => "letflow-mes-core",
  "version" => "0.12.0",
  "bpm_export_schema_version" => Letflow.Definitions.ExportImport.export_schema_version(),
  "exported_at" => "2026-12-03T00:00:00Z",
  "definitions" => [batch_movement_definition],
  "variable_schemas" => [],
  # MUST stay [] (decision 0027).
  "service_catalog_entries" => [],
  "entity_definitions" => packed,
  "manifest" => %{"required_roles" => []}
}

output = Path.join(pack_dir, "pack.json")
File.write!(output, Jason.encode!(document, pretty: true) <> "\n")
IO.puts("wrote #{output} (#{length(packed)} entity definitions)")
